unit RetroTune.Decoder.TRDOS;
{$mode Delphi}{$H+}
interface

implementation

uses
  SysUtils, Classes, Generics.Collections, RetroTune.Decoder,
  RetroTune.Binary;

type
  TDiskSong = record
    Name, Extension: string;
    Data: TBytes;
    Info: TTuneInfo;
  end;

  TDiskEntry = record
    BaseName: string;
    Ext: Char;
    Data: TBytes;
  end;

  { TTRDOSDecoder }

  TTRDOSDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FSongs: TArray<TDiskSong>;
    FBase: ITuneDecoder;
    FInfo: TTuneInfo;
  public
    constructor Create(const Data: TBytes; SCL: Boolean);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

function BE16(const Data: TBytes; At: Integer): Word; inline;
begin
  Result := (Word(Data[At]) shl 8) or Data[At + 1];
end;

function Signature(const Data: TBytes; At: Integer; const Text: AnsiString): Boolean;
var
  i: Integer;
begin
  Result := False;
  if (At < 0) or (At > Length(Data) - Length(Text)) then
    Exit;
  for I := 1 to Length(Text) do
    if Data[At + I - 1] <> Ord(Text[I]) then
      Exit;
  Result := True;
end;

// TR-DOS порядок склейки: .C — первая часть (заголовок/код плеера), затем .0, .1, .2, …
function FragmentOrder(Ext: Char): Integer;
begin
  if Ext = 'C' then
    Result := -1
  else if CharInSet(Ext, ['0'..'9']) then
    Result := Ord(Ext) - Ord('0')
  else
    Result := 1000 + Ord(Ext);
end;

function FindMusic(const Data: TBytes; out Module: TBytes; out Extension: string;
  out Decoder: ITuneDecoder): Boolean;
var
  Candidates: TList<string>;
  At: Integer;
  D, Second, Both: TBytes;
  CheckDecoder: ITuneDecoder;
  FirstSize, SecondSize, Footer, I: Integer;
  Next: Integer;
  Ext: string;
  Valid: Boolean;

  procedure Add(const Ext: string);
  begin
    if not Candidates.Contains(Ext) then
    begin
      WriteLn(ErrOutput, Format('[FindMusic] candidate: %s', [Ext]));
      Candidates.Add(Ext);
    end;
  end;

  function PointerAt(P: Integer; Minimum: Integer = 0): Boolean;
  var
    V: Word;
  begin
    V := LE16(Data, P);
    Result := (V >= Minimum) and (V < Length(Data));
  end;

  // MoonBlaster 1.4 (.mbm) — без магии, структурная эвристика.
  function LooksLikeMBM: Boolean;
  var
    Start, Count, Table, PatternCount, i: Integer;
    Number: Byte;
  begin
    Result := False;
    if Length(Data) < 377 then
      Exit;
    Start := Ord(Data[0] = $FF);
    Count := Integer(Data[Start]) + 1;
    if (Count < 1) or (Count > 201) then
      Exit;
    Table := Start + 376 + Count;
    if Table + Count > Length(Data) then
      Exit;
    PatternCount := 0;
    for i := 0 to Count - 1 do
    begin
      Number := Data[Start + 376 + I];
      if Number > PatternCount then
        PatternCount := Number;
    end;
    if PatternCount = 0 then
      Exit;
    if Table + PatternCount * 2 > Length(Data) then
      Exit;
    for I := 0 to PatternCount - 1 do
      if LE16(Data, Table + I * 2) > Length(Data) then
        Exit;
    Result := True;
  end;

begin
  Result := False;
  Module := nil;
  Extension := '';
  Decoder := nil;
  WriteLn(ErrOutput, Format('[FindMusic] enter, size=%d', [Length(Data)]));
  //if (Length(Data) < 10) or (Length(Data) > 65536) then
    if (Length(Data) < 10) or (Length(Data) > 1048576) then
  begin
    WriteLn(ErrOutput, '[FindMusic] size out of range, exit');
    Exit;
  end;
  Candidates := TList<string>.Create;
  try
    // PT3: ищем заголовок по всему файлу (модуль может идти после плеера).
    for At := 0 to Length(Data) - 201 do
      if Signature(Data, At, 'ProTracker 3.') or Signature(Data, At, 'Vortex Tracker') then
      begin
        WriteLn(ErrOutput, Format('[FindMusic] PT3 signature at %d', [At]));
        D := Copy(Data, At, Length(Data) - At);
        try
          Decoder := TTuneDecoders.OpenData(D, '.pt3');
          // TurboSound-плееры могут содержать два PT3 без TS-футера.
          if (D[98] = $20) and not Signature(D, Length(D) - 4, '02TS') and
             not Signature(D, Length(D) - 4, '03TS') then
          begin
            for Next := At + 202 to Length(Data) - 202 do
              if Signature(Data, Next, 'ProTracker 3.') or Signature(Data, Next, 'Vortex Tracker') then
              begin
                Second := Copy(Data, Next, Length(Data) - Next);
                CheckDecoder := nil;
                try
                  CheckDecoder := TTuneDecoders.OpenData(Second, '.pt3');
                  if Second[98] <> $20 then
                    Continue;
                  FirstSize := Next - At;
                  SecondSize := Length(Second);
                  Both := Copy(Data, At, Length(Data) - At);
                  Footer := Length(Both);
                  SetLength(Both, Footer + 16);
                  for I := 0 to 2 do
                  begin
                    Both[Footer + I] := Ord('PT3'[I + 1]);
                    Both[Footer + 6 + I] := Ord('PT3'[I + 1]);
                  end;
                  Both[Footer + 3] := Ord('!');
                  Both[Footer + 9] := Ord('!');
                  Both[Footer + 4] := FirstSize and 255;
                  Both[Footer + 5] := (FirstSize shr 8) and 255;
                  Both[Footer + 10] := SecondSize and 255;
                  Both[Footer + 11] := (SecondSize shr 8) and 255;
                  for I := 0 to 3 do
                    Both[Footer + 12 + I] := Ord('02TS'[I + 1]);
                  Decoder := TTuneDecoders.OpenData(Both, '.pt3');
                  D := Both;
                  WriteLn(ErrOutput, '[FindMusic] PT3 TurboSound combined');
                  Break;
                except
                  on E: EArgumentException do
                    CheckDecoder := nil;
                end;
              end;
          end;
          Module := D;
          Extension := '.pt3';
          WriteLn(ErrOutput, '[FindMusic] PT3 OK -> exit True');
          Exit(True);
        except
          on E: Exception do
          begin
            WriteLn(ErrOutput, Format('[FindMusic] PT3 OpenData failed: %s: %s',
              [E.ClassName, E.Message]));
            Decoder := nil;
          end;
        end;
      end;

    // MOD: магия на смещении 1080, но ищем по всему файлу (C может быть кодом плеера).
    if Length(Data) >= 1084 then
    begin
      WriteLn(ErrOutput, '[FindMusic] scanning MOD magic...');
      for At := 0 to Length(Data) - 1084 do
      begin
        if Signature(Data, At + 1080, 'M.K.') or
           Signature(Data, At + 1080, 'M!K!') or
           Signature(Data, At + 1080, 'M&K!') or
           Signature(Data, At + 1080, 'FLT4') or
           Signature(Data, At + 1080, 'FLT8') or
           Signature(Data, At + 1080, '4CHN') or
           Signature(Data, At + 1080, '6CHN') or
           Signature(Data, At + 1080, '8CHN') or
           Signature(Data, At + 1080, 'OCTA') or
           Signature(Data, At + 1080, 'CD81') or
           Signature(Data, At + 1080, 'OKTA') or
           Signature(Data, At + 1080, 'FA04') or
           Signature(Data, At + 1080, 'FA08') then
        begin
          WriteLn(ErrOutput, Format('[FindMusic] MOD magic at %d (module offset %d)',
            [At + 1080, At]));
          D := Copy(Data, At, Length(Data) - At);
          WriteLn(ErrOutput, Format('[FindMusic] MOD OpenData size=%d', [Length(D)]));
          try
            Decoder := TTuneDecoders.OpenData(D, '.mod');
            Module := D;
            Extension := '.mod';
            WriteLn(ErrOutput, '[FindMusic] MOD OK -> exit True');
            Exit(True);
          except
            on E: Exception do
            begin
              WriteLn(ErrOutput, Format('[FindMusic] MOD OpenData failed: %s: %s',
                [E.ClassName, E.Message]));
              Decoder := nil;
            end;
          end;
        end;
      end;
      // 15-инструментный старый MOD (ST/NT) — фолбэк.
      if (Length(Data) >= 600) and (Signature(Data, 1080, 'N.T.')) then
      begin
        WriteLn(ErrOutput, '[FindMusic] old MOD (N.T.) signature');
        Add('.mod');
      end;
    end
    else
      WriteLn(ErrOutput, Format('[FindMusic] too small for MOD: %d < 1084', [Length(Data)]));

    // Ultimate SoundTracker (15 инструментов, без магии).
    if (Length(Data) >= 600) and (Data[470] >= 1) and (Data[470] <= 128) and
       (Data[471] <= 127) and (Data[471] < Data[470]) then
    begin
      WriteLn(ErrOutput, '[FindMusic] UST heuristic passed, validating...');
      Valid := True;
      for I := 0 to 14 do
      begin
        FirstSize := BE16(Data, 20 + I * 30 + 22) * 2;
        if (FirstSize > $FFFF) or ((FirstSize mod 2) <> 0) then
        begin
          Valid := False;
          Break;
        end;
      end;
      if Valid then
      begin
        for I := 0 to Data[470] - 1 do
          if Data[472 + I] > 127 then
          begin
            Valid := False;
            Break;
          end;
        if Valid then
        begin
          WriteLn(ErrOutput, '[FindMusic] UST OK');
          Add('.ust');
        end;
      end;
    end;

    // MoonBlaster: MBMS + $10; .mbm — только структура.
    if (Length(Data) >= 6) and Signature(Data, 0, 'MBMS') and (Data[4] = $10) then
      case Data[5] of
        $01: Add('.mfm');
        $07, $08: Add('.mwm');
      end
    else if LooksLikeMBM then
    begin
      WriteLn(ErrOutput, '[FindMusic] LooksLikeMBM OK');
      Add('.mbm');
    end;

    if Signature(Data, 0, 'PSID') or Signature(Data, 0, 'RSID') then
      Add('.sid');
    if Signature(Data, 0, 'CHIPTUNE') then
      Add('.chi');
    if Signature(Data, 0, 'PSC') or Signature(Data, 0, 'PRO SOUND CREATOR') then
      Add('.psc');
    if (Length(Data) >= 4) and (Data[1] = Ord('G')) and (Data[2] = Ord('T')) and (Data[3] = Ord('R')) then
      Add('.gtr');
    if Signature(Data, 0, 'FAST TRACKER') or Signature(Data, 0, 'FastTracker') then
      Add('.ftc');

    if (Data[0] > 0) and (Data[0] <= 32) then
    begin
      if (Data[8] > 0) and (Data[1] < Data[8]) and (9 + Integer(Data[8]) <= Length(Data)) and
         PointerAt(2, 9 + Integer(Data[8])) and PointerAt(4) and PointerAt(6) then
        Add('.asc');
      if (Data[7] > 0) and (8 + Integer(Data[7]) <= Length(Data)) and
         PointerAt(1, 8 + Integer(Data[7])) and PointerAt(3) and PointerAt(5) then
        Add('.as0');
      if (Length(Data) >= 100) and (Data[1] > 0) and (Data[2] < Data[1]) and
         PointerAt(67, 99 + Integer(Data[1])) then
        Add('.pt1');
      if (Length(Data) >= 132) and (Data[1] > 0) and (Data[2] < Data[1]) and
         PointerAt(99, 131 + Integer(Data[1])) then
        Add('.pt2');
      if (Length(Data) >= 27) and PointerAt(1, 27) and PointerAt(3, 27) and PointerAt(5, 27) then
        Add('.stc');
      if PointerAt(1, 10) and PointerAt(3, 10) and PointerAt(5, 10) and PointerAt(7, 10) then
        Add('.stp');
    end;
    if (Length(Data) >= 140) and PointerAt(71, 140) and PointerAt(74, 140) and
       (Data[73] > 0) and (Data[73] < 32) then
      Add('.psc');
    if (Length(Data) >= 214) and (Data[69] > 0) and (Data[69] <= 32) and PointerAt(75, 214) then
      Add('.ftc');
    if (LE16(Data, 0) >= 8) and PointerAt(0, 8) and PointerAt(2, 8) and PointerAt(4, 8) and PointerAt(6, 8) then
      Add('.psm');
    if (Length(Data) >= 12) and (LE16(Data, 2) >= 10) and (LE16(Data, 4) > LE16(Data, 2)) and
       (LE16(Data, 6) > LE16(Data, 4)) and (LE16(Data, 8) > LE16(Data, 6)) then
      Add('.sqt');

    WriteLn(ErrOutput, Format('[FindMusic] total candidates: %d', [Candidates.Count]));
    for Ext in Candidates do
    begin
      WriteLn(ErrOutput, Format('[FindMusic] trying %s...', [Ext]));
      try
        Decoder := TTuneDecoders.OpenData(Data, Ext);
        Module := Copy(Data);
        Extension := Ext;
        WriteLn(ErrOutput, Format('[FindMusic] %s OK -> exit True', [Ext]));
        Exit(True);
      except
        on E: Exception do
        begin
          WriteLn(ErrOutput, Format('[FindMusic] %s failed: %s: %s',
            [Ext, E.ClassName, E.Message]));
          Decoder := nil;
        end;
      end;
    end;
    WriteLn(ErrOutput, '[FindMusic] no match, exit False');
  finally
    Candidates.Free;
  end;
end;

constructor TTRDOSDecoder.Create(const Data: TBytes; SCL: Boolean);
var
  Entries, Cursor, EntrySize, Directory, Skipped: Integer;
  Songs: TList<TDiskSong>;
  EndOffset: Integer;
  Sum: UInt64;
  I, J: Integer;
  Used: TArray<Boolean>;
  Entry: Integer;
  Size, Start: Integer;
  Sector: Integer;
  FileLength: Integer;
  FileData: TBytes;
  Song: TDiskSong;
  Decoder: ITuneDecoder;
  Found: Boolean;
  AllEntries: TArray<TDiskEntry>;
  Groups: TDictionary<string, TList<Integer>>;
  Frags: TList<Integer>;
  Merged: TBytes;
  BaseName: string;
  GroupFound: Boolean;

  function CompareFragIndices(const A, B: Integer): Integer;
  begin
    Result := FragmentOrder(AllEntries[A].Ext) -
              FragmentOrder(AllEntries[B].Ext);
  end;

begin
  inherited Create;
  Skipped := 0;
  Songs := TList<TDiskSong>.Create;
  Groups := TDictionary<string, TList<Integer>>.Create;
  try
    if SCL then
    begin
      RequireBytes(Data, 0, 9);
      if not Signature(Data, 0, 'SINCLAIR') or (Data[8] = 0) then
        raise EArgumentException.Create('Invalid SCL header');
      Entries := Data[8];
      EntrySize := 14;
      Directory := 9;
      RequireBytes(Data, Directory, Entries * EntrySize);
      Cursor := 9 + Entries * 14;
      EndOffset := Cursor;
      for I := 0 to Entries - 1 do
        Inc(EndOffset, Integer(Data[Directory + I * EntrySize + 13]) * 256);
      RequireBytes(Data, EndOffset, 4);
      if Length(Data) <> EndOffset + 4 then
        raise EArgumentException.Create('Invalid SCL payload size');
      Sum := 0;
      for I := 0 to EndOffset - 1 do
        Inc(Sum, Data[I]);
      if LE32(Data, EndOffset) <> Cardinal(Sum and $FFFFFFFF) then
        raise EArgumentException.Create('Invalid SCL checksum');
      FInfo.FormatName := 'SCL';
      WriteLn(ErrOutput, Format('[TRDOS] SCL container, entries=%d', [Entries]));
    end
    else
    begin
      RequireBytes(Data, 0, 4096);
      if (Length(Data) mod 256 <> 0) or (Data[$8E7] <> $10) or not (Data[$8E3] in [$16..$19]) then
        raise EArgumentException.Create('Invalid TR-DOS disk header');
      if Length(Data) > 655360 then
        raise EArgumentException.Create('TRD exceeds 640 KiB');
      Entries := 128;
      EntrySize := 16;
      Directory := 0;
      Cursor := 0;
      FInfo.FormatName := 'TRD';
      FInfo.Title := TextField(Data, $8F5, 8);
      WriteLn(ErrOutput, Format('[TRDOS] TRD container, title="%s"', [FInfo.Title]));
    end;

    SetLength(Used, Length(Data) div 256);
    if not SCL then
      for I := 0 to 15 do
        Used[I] := True;

    // 1. Читаем все записи каталога (точная FileLength, не Size).
    SetLength(AllEntries, 0);
    for I := 0 to Entries - 1 do
    begin
      Entry := Directory + I * EntrySize;
      if not SCL and (Data[Entry] = 0) then
        Break;
      Size := Integer(Data[Entry + 13]) * 256;
      Start := Cursor;
      if SCL then
        Inc(Cursor, Size)
      else
      begin
        if Data[Entry] = 1 then
          Continue;
        if Data[Entry + 14] >= 16 then
          raise EArgumentException.Create('Invalid TRD sector');
        Start := (Integer(Data[Entry + 15]) * 16 + Data[Entry + 14]) * 256;
      end;
      RequireBytes(Data, Start, Size);
      if Size = 0 then
        Continue;
      if not SCL then
        for Sector := Start div 256 to (Start + Size) div 256 - 1 do
        begin
          if Used[Sector] then
            raise EArgumentException.Create('Overlapping TRD files');
          Used[Sector] := True;
        end;
      FileLength := Integer(LE16(Data, Entry + 11));
      if (FileLength <= 0) or (FileLength > Size) then
        FileLength := Size;
      FileData := Copy(Data, Start, FileLength);
      J := Length(AllEntries);
      SetLength(AllEntries, J + 1);
      AllEntries[J].BaseName := TextField(Data, Entry, 8);
      AllEntries[J].Ext := Char(Data[Entry + 8]);
      AllEntries[J].Data := FileData;
      WriteLn(ErrOutput, Format('[TRDOS] entry %d: "%s.%s" size=%d filelen=%d',
        [J, AllEntries[J].BaseName, AllEntries[J].Ext, Size, FileLength]));
    end;

    // 2. Группируем по базовому имени.
    for I := 0 to High(AllEntries) do
    begin
      if AllEntries[I].BaseName = '' then
        Continue;
      if not Groups.TryGetValue(AllEntries[I].BaseName, Frags) then
      begin
        Frags := TList<Integer>.Create;
        Groups.Add(AllEntries[I].BaseName, Frags);
      end;
      Frags.Add(I);
    end;
    WriteLn(ErrOutput, Format('[TRDOS] groups: %d', [Groups.Count]));

    // 3. Для каждой группы: сначала каждый фрагмент отдельно, затем склейка C+0+1+…
    for BaseName in Groups.Keys do
    begin
      Frags := Groups[BaseName];
      GroupFound := False;
      WriteLn(ErrOutput, Format('[TRDOS] === group "%s" (%d frags) ===', [BaseName, Frags.Count]));

      // 3a. Каждый фрагмент отдельно.
      for J := 0 to Frags.Count - 1 do
      begin
        if Length(AllEntries[Frags[J]].Data) = 0 then
          Continue;
        WriteLn(ErrOutput, Format('[TRDOS]   3a try "%s.%s" size=%d',
          [AllEntries[Frags[J]].BaseName, AllEntries[Frags[J]].Ext,
           Length(AllEntries[Frags[J]].Data)]));
        Song := Default(TDiskSong);
        Decoder := nil;
        try
          if FindMusic(AllEntries[Frags[J]].Data, Song.Data, Song.Extension, Decoder) then
          begin
            Song.Name := AllEntries[Frags[J]].BaseName + '.' + AllEntries[Frags[J]].Ext;
            Song.Info := Decoder.GetInfo;
            Songs.Add(Song);
            GroupFound := True;
            WriteLn(ErrOutput, Format('[TRDOS]   3a FOUND as %s', [Song.Extension]));
            Break; // нашли — склейка не нужна
          end;
        except
          on E: Exception do
            WriteLn(ErrOutput, Format('[TRDOS]   3a FindMusic raised: %s: %s',
              [E.ClassName, E.Message]));
        end;
      end;
      if GroupFound then
        Continue;

      // 3b. Склейка фрагментов C, 0, 1, 2, … (только эти расширения).
      // Сортируем вручную по FragmentOrder (FPC без анонимных методов).
      for I := 1 to Frags.Count - 1 do
      begin
        J := I;
        while (J > 0) and
              (FragmentOrder(AllEntries[Frags[J - 1]].Ext) >
               FragmentOrder(AllEntries[Frags[J]].Ext)) do
        begin
          Frags.Exchange(J - 1, J);
          Dec(J);
        end;
      end;

      Merged := nil;
      for J := 0 to Frags.Count - 1 do
      begin
        if not ((AllEntries[Frags[J]].Ext = 'C') or
                CharInSet(AllEntries[Frags[J]].Ext, ['0'..'9'])) then
          Continue;
        Merged := Merged + AllEntries[Frags[J]].Data;
      end;

      WriteLn(ErrOutput, Format('[TRDOS]   3b merged size=%d', [Length(Merged)]));

      if Length(Merged) > 0 then
      begin
        Song := Default(TDiskSong);
        Decoder := nil;
        try
          Found := FindMusic(Merged, Song.Data, Song.Extension, Decoder);
        except
          on E: Exception do
          begin
            WriteLn(ErrOutput, Format('[TRDOS]   3b FindMusic raised: %s: %s',
              [E.ClassName, E.Message]));
            Found := False;
          end;
        end;
        if Found then
        begin
          Song.Name := BaseName + ' (merged)';
          Song.Info := Decoder.GetInfo;
          Songs.Add(Song);
          WriteLn(ErrOutput, Format('[TRDOS]   3b FOUND as %s', [Song.Extension]));
        end
        else
        begin
          Inc(Skipped);
          WriteLn(ErrOutput, '[TRDOS]   3b not found');
        end;
      end;
    end;

    WriteLn(ErrOutput, Format('[TRDOS] total songs=%d skipped=%d',
      [Songs.Count, Skipped]));

    if Songs.Count = 0 then
      raise EArgumentException.Create('No supported music found in TR-DOS image');

    FSongs := Songs.ToArray;
    FInfo.TrackCount := Length(FSongs);
    FInfo.SampleRate := 44100;
    FInfo.Channels := 2;
    FInfo.DefaultTrack := 0;
    SetLength(FInfo.TrackNames, FInfo.TrackCount);
    SetLength(FInfo.TrackDurations, FInfo.TrackCount);
    for I := 0 to FInfo.TrackCount - 1 do
    begin
      FInfo.TrackNames[I] := FSongs[I].Name + ' (' + FSongs[I].Info.FormatName + ')';
      if FSongs[I].Info.Title <> '' then
        FInfo.TrackNames[I] := FInfo.TrackNames[I] + ' — ' + FSongs[I].Info.Title;
      FInfo.TrackDurations[I] := -1;
      if Length(FSongs[I].Info.TrackDurations) > 0 then
        FInfo.TrackDurations[I] := FSongs[I].Info.TrackDurations[0];
      WriteLn(ErrOutput, Format('[TRDOS] track %d: %s', [I, FInfo.TrackNames[I]]));
    end;
    FInfo.Details := Format('%d music files; %d non-music or unsupported files',
      [FInfo.TrackCount, Skipped]);
    SelectTrack(0);
  finally
    for Frags in Groups.Values do
      Frags.Free;
    Groups.Free;
    Songs.Free;
  end;
end;

destructor TTRDOSDecoder.Destroy;
begin
  inherited;
end;

function TTRDOSDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TTRDOSDecoder.SelectTrack(Index: Integer);
begin
  WriteLn(ErrOutput, Format('[TRDOS] SelectTrack(%d)', [Index]));
  if (Index < 0) or (Index >= Length(FSongs)) then
    raise EArgumentOutOfRangeException.Create('TR-DOS music file');
  FBase := TTuneDecoders.OpenData(FSongs[Index].Data, FSongs[Index].Extension);
  FBase.SelectTrack(0);
end;

function TTRDOSDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
begin
  if (Frames < 0) or (Frames > 4096) or (Frames > Length(Samples) div 2) then
    raise EArgumentOutOfRangeException.Create('Invalid PCM frame count');
  Result := FBase.Render(Samples, Frames);
end;

function TTRDOSDecoder.SeekTo(Seconds: Double): Double;
begin
  Result := FBase.SeekTo(Seconds);
end;

function OpenTRD(const Data: TBytes): ITuneDecoder;
begin
  Result := TTRDOSDecoder.Create(Data, False);
end;

function OpenSCL(const Data: TBytes): ITuneDecoder;
begin
  Result := TTRDOSDecoder.Create(Data, True);
end;

initialization
  TTuneDecoders.RegisterFormat('.trd', 'TR-DOS disk image', OpenTRD);
  TTuneDecoders.RegisterFormat('.scl', 'SINCLAIR disk archive', OpenSCL);

end.
