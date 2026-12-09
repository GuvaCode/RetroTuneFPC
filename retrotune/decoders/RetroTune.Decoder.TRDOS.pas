unit RetroTune.Decoder.TRDOS;
{$mode Delphi}{$H+}
interface

implementation

uses
  SysUtils, Classes, Math, Generics.Collections, RetroTune.Decoder, System.UITypes,
  RetroTune.Binary, Core.Emulation.Types;//, ZX.Console, ZX.Machine;

type
  TDiskSong = record
    Name, Extension: string;
    Data: TBytes;
    Info: TTuneInfo;
  end;

  { TTRDOSDecoder }

  TTRDOSDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FSongs: TArray<TDiskSong>;
    FBase: ITuneDecoder;
    FInfo: TTuneInfo;
    // Emulation mode (BASIC loaders)
    FDiskData: TBytes;
    FPrograms: TArray<string>;
   // FConsole: TZXConsole;
    FDiskFrame, FDiskPosition: Integer;
   // procedure RunProgram(const Name: string);
  public
    constructor Create(const Data: TBytes; SCL: Boolean);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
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

function FindMusic(const Data: TBytes; out Module: TBytes; out Extension: string; out Decoder: ITuneDecoder): Boolean;
var
  Candidates: TList<string>;
  At: Integer;
  D, Second, Both, Checked: TBytes;
  CheckDecoder: ITuneDecoder;
  FirstSize, SecondSize, Footer, I: Integer;
  Next: Integer;
  Ext: string;

  procedure Add(const Ext: string);
  begin
    if not Candidates.Contains(Ext) then
      Candidates.Add(Ext);
  end;

  function PointerAt(P: Integer; Minimum: Integer = 0): Boolean;
  var
    V: Word;
  begin
    V := LE16(Data, P);
    Result := (V >= Minimum) and (V < Length(Data));
  end;

  // MoonBlaster 1.4 (.mbm) has no magic signature. Structural plausibility:
  // optional $FF edit marker, order count 1..201, header + order table in bounds,
  // and at least one pattern pointer inside the file.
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
  if (Length(Data) < 10) or (Length(Data) > 65536) then
    Exit;
  Candidates := TList<string>.Create;
  try
    // A compiled TR-DOS file can contain a PT3 module after its executable player.
    for At := 0 to Length(Data) - 201 do
      if Signature(Data, At, 'ProTracker 3.') or Signature(Data, At, 'Vortex Tracker') then
      begin
        D := Copy(Data, At, Length(Data) - At);
        try
          Decoder := TTuneDecoders.OpenData(D, '.pt3');
          // Compiled TurboSound players can contain two modules without a TS footer.
          // Keep native PT3 TurboSound intact; otherwise validate every second header.
          if (D[98] = $20) and not Signature(D, Length(D) - 4, '02TS') and not Signature(D, Length(D) - 4, '03TS') then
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
                  Break;
                except
                  on E: EArgumentException do
                    CheckDecoder := nil;
                end;
              end;
          end;
          Module := D;
          Extension := '.pt3';
          Exit(True);
        except
          on E: EArgumentException do
            Decoder := nil;
        end;
      end;

    // MoonBlaster: MBMS + $10 covers both .mwm and .mfm; byte 5 distinguishes them.
    // .mbm has no MBMS signature and is detected by structure only.
    if (Length(Data) >= 6) and Signature(Data, 0, 'MBMS') and (Data[4] = $10) then
      case Data[5] of
        $01: Add('.mfm');
        $07, $08: Add('.mwm');
      end
    else if LooksLikeMBM then
      Add('.mbm');

    if Signature(Data, 0, 'PSID') or Signature(Data, 0, 'RSID') then
      Add('.sid');
    if Signature(Data, 0, 'CHIPTUNE') then
      Add('.chi');
    if Signature(Data, 0, 'PSC') or Signature(Data, 0, 'PRO SOUND CREATOR') then
      Add('.psc');
    if (Data[1] = Ord('G')) and (Data[2] = Ord('T')) and (Data[3] = Ord('R')) then
      Add('.gtr');
    if Signature(Data, 0, 'FAST TRACKER') or Signature(Data, 0, 'FastTracker') then
      Add('.ftc');

    if (Data[0] > 0) and (Data[0] <= 32) then
    begin
      // ASC v1: tempo/loop, three relative tables, position count and indices.
      if (Data[8] > 0) and (Data[1] < Data[8]) and (9 + Integer(Data[8]) <= Length(Data)) and PointerAt(2, 9 + Integer(Data[8])) and PointerAt(4) and PointerAt(6) then
        Add('.asc');
      if (Data[7] > 0) and (8 + Integer(Data[7]) <= Length(Data)) and PointerAt(1, 8 + Integer(Data[7])) and PointerAt(3) and PointerAt(5) then
        Add('.as0');
      if (Length(Data) >= 100) and (Data[1] > 0) and (Data[2] < Data[1]) and PointerAt(67, 99 + Integer(Data[1])) then
        Add('.pt1');
      if (Length(Data) >= 132) and (Data[1] > 0) and (Data[2] < Data[1]) and PointerAt(99, 131 + Integer(Data[1])) then
        Add('.pt2');
      if (Length(Data) >= 27) and PointerAt(1, 27) and PointerAt(3, 27) and PointerAt(5, 27) then
        Add('.stc');
      if PointerAt(1, 10) and PointerAt(3, 10) and PointerAt(5, 10) and PointerAt(7, 10) then
        Add('.stp');
    end;
    if (Length(Data) >= 140) and PointerAt(71, 140) and PointerAt(74, 140) and (Data[73] > 0) and (Data[73] < 32) then
      Add('.psc');
    if (Length(Data) >= 214) and (Data[69] > 0) and (Data[69] <= 32) and PointerAt(75, 214) then
      Add('.ftc');
    if (LE16(Data, 0) >= 8) and PointerAt(0, 8) and PointerAt(2, 8) and PointerAt(4, 8) and PointerAt(6, 8) then
      Add('.psm');
    if (Length(Data) >= 12) and (LE16(Data, 2) >= 10) and (LE16(Data, 4) > LE16(Data, 2)) and (LE16(Data, 6) > LE16(Data, 4)) and (LE16(Data, 8) > LE16(Data, 6)) then
      Add('.sqt');
    for Ext in Candidates do
    begin
      try
        Decoder := TTuneDecoders.OpenData(Data, Ext);
        Module := Copy(Data);
        Extension := Ext;
        Exit(True);
      except
        on E: EArgumentException do
          Decoder := nil;
        on E: ERangeError do
          Decoder := nil;
        on E: ENotSupportedException do
          Decoder := nil;
      end;
    end;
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
  I: Integer;
  Used: TArray<Boolean>;
  Entry: Integer;
  Size, Start: Integer;
  Sector: Integer;
  FileLength: Integer;
  FileData: TBytes;
  Song: TDiskSong;
  Decoder: ITuneDecoder;
  Found, Valid: Boolean;
  Programs: TArray<string>;
  Name: String;
  C: Char;
begin
  inherited Create;
  Skipped := 0;
  Songs := TList<TDiskSong>.Create;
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
    end;
    SetLength(Used, Length(Data) div 256);
    if not SCL then
      for I := 0 to 15 do
        Used[I] := True;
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
      Song := Default(TDiskSong);
      Decoder := nil;
      Found := FindMusic(FileData, Song.Data, Song.Extension, Decoder);
      if not Found and (FileLength < Size) then
        Found := FindMusic(Copy(Data, Start, Size), Song.Data, Song.Extension, Decoder);
      if Found then
      begin
        Song.Name := TextField(Data, Entry, 8) + '.' + Char(Data[Entry + 8]);
        Song.Info := Decoder.GetInfo;
        Songs.Add(Song);
      end
      else
      begin
        Inc(Skipped);
        // Some demos use a BASIC loader with machine code in subsequent sectors.
        if not SCL and (Data[Entry + 8] = Ord('B')) and (Size >= FileLength + 512) then
        begin
          Name := TextField(Data, Entry, 8);
          Valid := (Name <> '') and not SameText(Name, 'boot');
          for C in Name do
            Valid := Valid and CharInSet(C, ['A'..'Z', 'a'..'z', '0'..'9']);
          if Valid then
            Programs := Programs + [Name];
        end;
      end;
    end;
    if Songs.Count = 0 then
    begin
      if Length(Programs) = 0 then
        raise EArgumentException.Create('No supported music found in TR-DOS image');
      FDiskData := Data;
      FPrograms := Programs;
      FInfo.TrackCount := Length(Programs);
      SetLength(FInfo.TrackNames, FInfo.TrackCount);
      for I := 0 to FInfo.TrackCount - 1 do
        FInfo.TrackNames[I] := FPrograms[I];
      FInfo.SampleRate := 44100;
      FInfo.Channels := 2;
      FInfo.Details := 'TR-DOS BASIC loader / Pentagon 128 / AY and SAA1099';
      SetLength(FInfo.TrackDurations, FInfo.TrackCount);
      for I := 0 to FInfo.TrackCount - 1 do
        FInfo.TrackDurations[I] := -1;
      Exit;
    end;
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
    end;
    FInfo.Details := Format('%d music files; %d non-music or unsupported files', [FInfo.TrackCount, Skipped]);
    SelectTrack(0);
  finally
    Songs.Free;
  end;
end;

destructor TTRDOSDecoder.Destroy;
begin
  //FConsole.Free;
  inherited;
end;


{
procedure TTRDOSDecoder.RunProgram(const Name: string);

  procedure RunFrames(Count: Integer; Key: Byte = 0; Modifier: Byte = 0);
  var Keys: TZXHostKeys; Frame: Integer;
  begin
    Keys := Default(TZXHostKeys);
    if Key <> 0 then
      Keys[Key] := True;
    if Modifier <> 0 then
      Keys[Modifier] := True;
    FConsole.SetInput(Default(TEmulatorInput), Keys);
    for Frame := 1 to Count do
      FConsole.RunFrame;
  end;

  procedure Press(Key: Byte; Modifier: Byte = 0);
  begin
    RunFrames(5, Key, Modifier);
    RunFrames(8);
  end;

var Machine: TZXMachineConfig;
    Options: TZXRuntimeOptions;
    Active, Frame, Peak, I: Integer;
    PCM: TArray<SmallInt> ;
    C: Char;
    Modifier: Byte;
begin
  FreeAndNil(FConsole);
  FConsole := TZXConsole.Create;
  Machine := TZXMachineConfig.ForModel(zmPentagon128);
  Machine.SAA1099 := True;
  //FConsole.Load(FDiskData, 'music.trd', Machine);
  Options := TZXRuntimeOptions.Defaults;
  Options.AutoLoad := False;
  Options.DiskWriteProtected := True;
  FConsole.ApplyOptions(Options);

  RunFrames(420);
  Press(vk7, vkShift); // Wrap from Tape Loader to TR-DOS.
  Press(vkReturn);
  RunFrames(170);
  Press(vkR); // RUN keyword.
  Press(vkP, vkControl);
  for  C in Name do
  begin
    Modifier := 0;
    if CharInSet(C, ['A'..'Z']) then
      Modifier := vkShift;
    Press(Ord(UpCase(C)), Modifier);
  end;
  Press(vkP, vkControl);
  Press(vkReturn);

  // Let the disk loader finish, then retain the first frame with program audio.
  Active := 0;
  for Frame := 1 to 1800 do
  begin
    FConsole.RunFrame;
    if FConsole.CPU.ProgramCounter < $4000 then
      Continue;
    PCM := FConsole.Samples;
    Peak := 0;
    for I := 0 to FConsole.SampleFrames * 2 - 1 do
      Peak := Max(Peak, Abs(Integer(PCM[I])));
    if Peak > 48 then
      Inc(Active)
    else
      Active := 0;
    if Active = 2 then
    begin
      FDiskFrame := FConsole.SampleFrames;
      FDiskPosition := 0;
      Exit;
    end;
  end;
  FreeAndNil(FConsole);
  raise EArgumentException.CreateFmt('TR-DOS program %s did not start audio', [Name]);
end;
 }
function TTRDOSDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TTRDOSDecoder.SelectTrack(Index: Integer);
begin
  {if Length(FPrograms) <> 0 then
  begin
    if (Index < 0) or (Index >= Length(FPrograms)) then
      raise EArgumentOutOfRangeException.Create('TR-DOS program');
    RunProgram(FPrograms[Index]);
    Exit;
  end; }
  if (Index < 0) or (Index >= Length(FSongs)) then
    raise EArgumentOutOfRangeException.Create('TR-DOS music file');
  FBase := TTuneDecoders.OpenData(FSongs[Index].Data, FSongs[Index].Extension);
  FBase.SelectTrack(0);
end;

function TTRDOSDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var Count: Int64;
    PCM: TArray<SmallInt> ;
begin   //  Result := FBase.Render(Samples, Frames);
  if Length(FPrograms) = 0 then
    Exit(FBase.Render(Samples, Frames));
  if (Frames < 0) or (Frames > 4096) or (Frames > Length(Samples) div 2) then
    raise EArgumentOutOfRangeException.Create('Invalid PCM frame count');
 { if FConsole = nil then
    raise EInvalidOpException.Create('Select a TR-DOS program before rendering');
  Result := 0;
  while Result < Frames do
  begin
    if FDiskPosition >= FDiskFrame then
    begin
      FConsole.RunFrame;
      FDiskFrame := FConsole.SampleFrames;
      FDiskPosition := 0;
    end;
    Count := Min(FDiskFrame - FDiskPosition, Frames - Result);
    PCM := FConsole.Samples;
    Move(PCM[FDiskPosition * 2], Samples[Result * 2], Count * 4);
    Inc(Result, Count);
    Inc(FDiskPosition, Count);
  end;  }
end;

function TTRDOSDecoder.SeekTo(Seconds: Double): Double;
begin
  if Length(FPrograms) <> 0 then
    Exit(DefaultSeekTo(Self, Seconds));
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
