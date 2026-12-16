program rtune_browser;

{$mode Delphi}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF} dynlibs,
   initc, ncurses, panel,
  SysUtils, Classes, Math,
  RetroTune.Decoder,
  RetroTune.Player,
  RetroTune.Spectrum,
  // --- Консольные чиптюн-форматы ---
  RetroTune.Decoder.NSF,
  RetroTune.Decoder.NSFe,
  RetroTune.Decoder.SPC,
  RetroTune.Decoder.HES,
  RetroTune.Decoder.GBS,
  RetroTune.Decoder.KSS,
  RetroTune.Decoder.VGM,
  RetroTune.Decoder.XGM,
  RetroTune.Decoder.GYM,
  RetroTune.Decoder.DSF,
  // --- Домашние компьютеры ---
  RetroTune.Decoder.SID,
  Retrotune.Decoder.Atari,
  RetroTune.Decoder.AYDumps,
  RetroTune.Decoder.SAA,
  RetroTune.Decoder.TRDOS,
  RetroTune.Decoder.ZXTrackers,
  RetroTune.Decoder.TurboFM,
  RetroTune.Decoder.MoonBlaster,
  RetroTune.Decoder.MoonBlasterWave,
  // --- Контейнеры ---
  RetroTune.Decoder.Containers,
  // --- Трекерные модули ---
  RetroTune.Decoder.ProTracker,
  RetroTune.Decoder.PT3,
  RetroTune.Decoder.XM,
  RetroTune.Decoder.FC,
 // RetroTune.Decoder.S3M,        // TODO
  RetroTune.Decoder.Furnace,
  RetroTune.Decoder.OPLDumps,
  RetroTune.Decoder.AHX,
  // --- Цифровое аудио ---
  RetroTune.Decoder.Digital,
  RetroTune.Decoder.WAV,
  RetroTune.Decoder.MP3,
  RetroTune.Decoder.FLAC,
  RetroTune.Decoder.OGG,
  RetroTune.Decoder.QOA,
  // --- MIDI / синтез ---
  RetroTune.Decoder.MIDI;

const
  CLR_TITLE   = 1;
  CLR_DIR     = 2;
  CLR_FILE    = 3;
  CLR_SELECT  = 4;
  CLR_STATUS  = 5;
  CLR_INFO    = 6;
  CLR_P_BG     = 7;
  CLR_P_TITLE  = 8;
  CLR_P_TEXT   = 9;
  CLR_P_HILITE = 10;
  CLR_P_ERROR  = 11;
  CLR_P_GREEN  = 12;
  CLR_P_YELLOW = 13;
  CLR_P_RED    = 14;

  LC_ALL = 6;
  BAR_SYB = '▬';

type
  TFileEntry = record
    Name: string;
    IsDir: Boolean;
    FullPath: string;
  end;

  TFileList = array of TFileEntry;

var
  CurrentDir: string;
  FileList: TFileList;
  SelectedIndex: Integer;
  ScrollOffset: Integer;

  BrowserWin: PWINDOW;

  PlayerPanel: PPANEL;
  PlayerWin: PWINDOW;
  Player: TTunePlayer;
  Decoder: ITuneDecoder;
  Info: TTuneInfo;
  CurrentFile: string;
  TrackIdx: Integer;
  LoopEnabled: Boolean;
  VizEnabled: Boolean;
  StartTick: QWord;
  PlayerError: string;
  PlayerVisible: Boolean;

function LastPathComponent(const Path: string): string;
var
  P: string;
begin
  P := Path;
  while (Length(P) > 1) and (P[Length(P)] = '/') do
    P := Copy(P, 1, Length(P) - 1);
  Result := ExtractFileName(P);
end;

function IsSupportedFile(const FileName: string): Boolean;
var
  Ext: string;
  Formats: TArray<TTuneFormatInfo>;
  i: Integer;
begin
  Result := False;
  Ext := LowerCase(ExtractFileExt(FileName));
  Formats := TTuneDecoders.SupportedFormats;

  for i := 0 to High(Formats) do
  begin
    if SameText(Ext, Formats[i].Extension) then
      Exit(True);
  end;
end;

procedure LoadDirectory(const Path: string; const SelectName: string = '');
var
  SR: TSearchRec;
  Entry: TFileEntry;
  TempList: TFileList = nil;
  i, j: Integer;
  CleanPath: string;
begin
  CleanPath := Path;
  if CleanPath = '' then CleanPath := '/';
  while (Length(CleanPath) > 1) and (CleanPath[Length(CleanPath)] = '/') do
    CleanPath := Copy(CleanPath, 1, Length(CleanPath) - 1);

  CurrentDir := CleanPath;

  if CleanPath <> '/' then
  begin
    SetLength(TempList, 1);
    TempList[0].Name := '..';
    TempList[0].IsDir := True;
    TempList[0].FullPath := ExtractFileDir(CleanPath);
  end;

  if FindFirst(CleanPath + DirectorySeparator + '*', faAnyFile, SR) = 0 then
  begin
    repeat
      if (SR.Name <> '.') and (SR.Name <> '..') then
      begin
        Entry.Name := SR.Name;
        Entry.IsDir := (SR.Attr and faDirectory) <> 0;
        Entry.FullPath := CleanPath + DirectorySeparator + SR.Name;

        if Entry.IsDir or IsSupportedFile(Entry.Name) then
        begin
          SetLength(TempList, Length(TempList) + 1);
          TempList[High(TempList)] := Entry;
        end;
      end;
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;

  i := 0;
  if (Length(TempList) > 0) and (TempList[0].Name = '..') then
    i := 1;

  while i < High(TempList) do
  begin
    for j := i + 1 to High(TempList) do
    begin
      if (TempList[i].IsDir and not TempList[j].IsDir) or
         ((TempList[i].IsDir = TempList[j].IsDir) and
          (CompareText(TempList[i].Name, TempList[j].Name) > 0)) then
      begin
        Entry := TempList[i];
        TempList[i] := TempList[j];
        TempList[j] := Entry;
      end;
    end;
    Inc(i);
  end;

  FileList := TempList;
  SelectedIndex := 0;
  ScrollOffset := 0;

  if SelectName <> '' then
  begin
    for i := 0 to High(FileList) do
    begin
      if FileList[i].IsDir and (FileList[i].Name = SelectName) then
      begin
        SelectedIndex := i;
        Break;
      end;
    end;
  end;
end;

procedure DrawBrowser;
var
  MaxY, MaxX: Longint;
  i, DisplayY: Integer;
  Line: string;
begin
  getmaxyx(BrowserWin, MaxY, MaxX);
  werase(BrowserWin);

  wattron(BrowserWin, A_BOLD or COLOR_PAIR(CLR_TITLE));
  Line := 'RetroTune ver 0.1';
  while Length(Line) < MaxX do Line := Line + ' ';
  mvwaddstr(BrowserWin, 0, 0, PAnsiChar(AnsiString(Line)));
  wattroff(BrowserWin, A_BOLD or COLOR_PAIR(CLR_TITLE));

  wattron(BrowserWin, COLOR_PAIR(CLR_INFO));
  Line := 'Dir: ' + CurrentDir;
  while Length(Line) < MaxX do Line := Line + ' ';
  mvwaddstr(BrowserWin, 2, 0, PAnsiChar(AnsiString(Line)));
  wattroff(BrowserWin, COLOR_PAIR(CLR_INFO));

  DisplayY := 4;
  for i := ScrollOffset to High(FileList) do
  begin
    if DisplayY >= MaxY - 3 then Break;

    if i = SelectedIndex then
      wattron(BrowserWin, COLOR_PAIR(CLR_SELECT))
    else if FileList[i].IsDir then
      wattron(BrowserWin, COLOR_PAIR(CLR_DIR))
    else
      wattron(BrowserWin, COLOR_PAIR(CLR_FILE));

    if FileList[i].IsDir then
      Line := '[DIR] ' + FileList[i].Name
    else
      Line := ' ' + FileList[i].Name;

    if Length(Line) > MaxX then
      Line := Copy(Line, 1, MaxX);
    while Length(Line) < MaxX do
      Line := Line + ' ';

    mvwaddstr(BrowserWin, DisplayY, 0, PAnsiChar(AnsiString(Line)));

    if i = SelectedIndex then
      wattroff(BrowserWin, COLOR_PAIR(CLR_SELECT))
    else if FileList[i].IsDir then
      wattroff(BrowserWin, COLOR_PAIR(CLR_DIR))
    else
      wattroff(BrowserWin, COLOR_PAIR(CLR_FILE));

    Inc(DisplayY);
  end;

  while DisplayY < MaxY - 1 do
  begin
    Line := '';
    for i := 1 to MaxX do Line := Line + ' ';
    mvwaddstr(BrowserWin, DisplayY, 0, PAnsiChar(AnsiString(Line)));
    Inc(DisplayY);
  end;

  wattron(BrowserWin, COLOR_PAIR(CLR_STATUS));
  Line := ' Up/Down: Navigate   Enter: Select   q: Quit ';
  while Length(Line) < MaxX do Line := Line + ' ';
  mvwaddstr(BrowserWin, MaxY - 1, 0, PAnsiChar(AnsiString(Line)));
  wattroff(BrowserWin, COLOR_PAIR(CLR_STATUS));

  wnoutrefresh(BrowserWin);
end;

function FormatTime(Sec: Double): string;
var
  Total, M, S: Integer;
  SStr: string;
begin
  Total := Trunc(Sec);
  if Total < 0 then Total := 0;
  M := Total div 60;
  S := Total mod 60;
  SStr := IntToStr(S);
  if Length(SStr) < 2 then
    SStr := '0' + SStr;
  Result := IntToStr(M) + ':' + SStr;
end;

function GetStateName(State: TTunePlayerState): string;
begin
  case State of
    TTunePlayerState.Stopped:  Result := 'STOPPED ';
    TTunePlayerState.Playing:  Result := 'PLAYING ';
    TTunePlayerState.Paused:   Result := 'PAUSED  ';
    TTunePlayerState.Finished: Result := 'FINISHED';
  else
    Result := 'UNKNOWN ';
  end;
end;

procedure DrawPlayer;
var
  MaxY, MaxX: Longint;
  Status: TTunePlayerStatus;
  ProgressPct, BarWidth, Filled, i: Integer;
  Bar, TimeStr, Line: string;
  StereoSamples: TTuneStereoWindow;
  SampleRate, LevelL, LevelR, GreenEnd, YellowEnd, X, N: Integer;
  FLevels: TTuneStereoLevels;
begin
  if not PlayerVisible then Exit;
  if (not PlayerVisible) or (PlayerWin = nil) then Exit;
  getmaxyx(PlayerWin, MaxY, MaxX);
  werase(PlayerWin);

  wattron(PlayerWin, A_BOLD);
  box(PlayerWin, 0, 0);
  wattroff(PlayerWin, A_BOLD);

  wattron(PlayerWin, A_BOLD or COLOR_PAIR(CLR_P_TITLE));
  Line := ' RetroTune Player ';
  mvwaddstr(PlayerWin, 0, 2, PAnsiChar(AnsiString(Line)));
  wattroff(PlayerWin, A_BOLD or COLOR_PAIR(CLR_P_TITLE));

  if PlayerError <> '' then
  begin
    wattron(PlayerWin, A_BOLD or COLOR_PAIR(CLR_P_ERROR));
    Line := 'ERROR: ' + PlayerError;
    mvwaddstr(PlayerWin, 2, 2, PAnsiChar(AnsiString(Line)));
    Line := 'Press Esc to return to browser';
    mvwaddstr(PlayerWin, 4, 2, PAnsiChar(AnsiString(Line)));
    wattroff(PlayerWin, A_BOLD or COLOR_PAIR(CLR_P_ERROR));
  end
  else if Player <> nil then
  begin
    Status := Player.Status;

    wattron(PlayerWin, COLOR_PAIR(CLR_P_TEXT));
    Line := 'File  : ' + ExtractFileName(CurrentFile);
    mvwaddstr(PlayerWin, 2, 2, PAnsiChar(AnsiString(Line)));

    Line := 'Title : ' + Info.Title;
    mvwaddstr(PlayerWin, 3, 2, PAnsiChar(AnsiString(Line)));

    Line := 'Artist: ' + Info.Artist;
    mvwaddstr(PlayerWin, 4, 2, PAnsiChar(AnsiString(Line)));

    Line := 'Track : ' + IntToStr(TrackIdx + 1) + ' / ' + IntToStr(Info.TrackCount);
    mvwaddstr(PlayerWin, 5, 2, PAnsiChar(AnsiString(Line)));

    Line := 'Details: ' + Info.Details;
    mvwaddstr(PlayerWin, 6, 2, PAnsiChar(AnsiString(Line)));

    wattroff(PlayerWin, COLOR_PAIR(CLR_P_TEXT));

    wattron(PlayerWin, A_BOLD or COLOR_PAIR(CLR_P_HILITE));
    Line := 'Status: ' + GetStateName(Status.State);
    mvwaddstr(PlayerWin, 9, 2, PAnsiChar(AnsiString(Line)));
    wattroff(PlayerWin, A_BOLD or COLOR_PAIR(CLR_P_HILITE));

    if Status.DurationSeconds > 0 then
      ProgressPct := Trunc(Status.Seconds * 100 / Status.DurationSeconds)
    else
      ProgressPct := 0;
    if ProgressPct > 100 then ProgressPct := 100;

    BarWidth := MaxX - 6;
    if BarWidth > MaxX then BarWidth := 60;
    Filled := (BarWidth * ProgressPct) div 100;

    Bar := '[';
    for i := 1 to Filled do Bar := Bar + '█';
    for i := Filled + 1 to BarWidth do Bar := Bar + '░';
    Bar := Bar + ']';

    TimeStr := FormatTime(Status.Seconds) + ' / ' + FormatTime(Status.DurationSeconds) +
               '  (' + IntToStr(ProgressPct) + '%)';

    wattron(PlayerWin, COLOR_PAIR(CLR_P_TEXT));
    mvwaddstr(PlayerWin, 10, 2, PAnsiChar(AnsiString(TimeStr)));
    wattroff(PlayerWin, COLOR_PAIR(CLR_P_TEXT));

    wattron(PlayerWin, COLOR_PAIR(CLR_P_HILITE));
    mvwaddstr(PlayerWin, 11, 2, PAnsiChar(AnsiString(Bar)));
    wattroff(PlayerWin, COLOR_PAIR(CLR_P_HILITE));

    if LoopEnabled then
      Line := '[LOOP: ON ]'
    else
      Line := '[LOOP: OFF]';

    wattron(PlayerWin, COLOR_PAIR(CLR_P_TEXT));
    mvwaddstr(PlayerWin, 13, 2, PAnsiChar(AnsiString(Line)));
    wattroff(PlayerWin, COLOR_PAIR(CLR_P_TEXT));

    // --- Визуализация: цветной VU-метр L (14) и R (15) ---
    // Зелёный (0..50%), жёлтый (50..80%), красный (80..100%).
    if VizEnabled and (Info.SampleRate > 0) then
    begin
      Player.GetStereoVisualization(StereoSamples, SampleRate);
      AnalyzeStereo(StereoSamples, FLevels);

      BarWidth := MaxX - 6;
      if BarWidth < 10 then BarWidth := 10;
      if BarWidth > 120 then BarWidth := 120;

      GreenEnd  := (BarWidth * 50) div 100;
      YellowEnd := (BarWidth * 80) div 100;

      // ===== Левый канал — строка 14 =====
      LevelL := Round(FLevels.RMS[0] * BarWidth * 4);
      if LevelL < 0 then LevelL := 0;
      if LevelL > BarWidth then LevelL := BarWidth;

      X := 2;

      N := Min(LevelL, GreenEnd);
      if N > 0 then
      begin
        Line := '';
        for i := 1 to N do Line := Line + BAR_SYB;
        wattron(PlayerWin, COLOR_PAIR(CLR_P_GREEN));
        mvwaddstr(PlayerWin, 14, X, PAnsiChar(AnsiString(Line)));
        wattroff(PlayerWin, COLOR_PAIR(CLR_P_GREEN));
      end;
      Inc(X, N);

      N := Min(LevelL, YellowEnd) - GreenEnd;
      if N > 0 then
      begin
        Line := '';
        for i := 1 to N do Line := Line + BAR_SYB;
        wattron(PlayerWin, COLOR_PAIR(CLR_P_YELLOW));
        mvwaddstr(PlayerWin, 14, X, PAnsiChar(AnsiString(Line)));
        wattroff(PlayerWin, COLOR_PAIR(CLR_P_YELLOW));
      end;
      Inc(X, N);

      N := LevelL - YellowEnd;
      if N > 0 then
      begin
        Line := '';
        for i := 1 to N do Line := Line + BAR_SYB;
        wattron(PlayerWin, COLOR_PAIR(CLR_P_RED));
        mvwaddstr(PlayerWin, 14, X, PAnsiChar(AnsiString(Line)));
        wattroff(PlayerWin, COLOR_PAIR(CLR_P_RED));
      end;
      Inc(X, N);

      N := BarWidth - LevelL;
      if N > 0 then
      begin
        Line := '';
        for i := 1 to N do Line := Line;/// + '';
        mvwaddstr(PlayerWin, 14, X, PAnsiChar(AnsiString(Line)));
      end;

      // ===== Правый канал — строка 15 =====
      LevelR := Round(FLevels.RMS[1] * BarWidth * 4);
      if LevelR < 0 then LevelR := 0;
      if LevelR > BarWidth then LevelR := BarWidth;

      X := 2;

      N := Min(LevelR, GreenEnd);
      if N > 0 then
      begin
        Line := '';
        for i := 1 to N do Line := Line + BAR_SYB;
        wattron(PlayerWin, COLOR_PAIR(CLR_P_GREEN));
        mvwaddstr(PlayerWin, 15, X, PAnsiChar(AnsiString(Line)));
        wattroff(PlayerWin, COLOR_PAIR(CLR_P_GREEN));
      end;
      Inc(X, N);

      N := Min(LevelR, YellowEnd) - GreenEnd;
      if N > 0 then
      begin
        Line := '';
        for i := 1 to N do Line := Line + BAR_SYB;
        wattron(PlayerWin, COLOR_PAIR(CLR_P_YELLOW));
        mvwaddstr(PlayerWin, 15, X, PAnsiChar(AnsiString(Line)));
        wattroff(PlayerWin, COLOR_PAIR(CLR_P_YELLOW));
      end;
      Inc(X, N);

      N := LevelR - YellowEnd;
      if N > 0 then
      begin
        Line := '';
        for i := 1 to N do Line := Line + BAR_SYB;
        wattron(PlayerWin, COLOR_PAIR(CLR_P_RED));
        mvwaddstr(PlayerWin, 15, X, PAnsiChar(AnsiString(Line)));
        wattroff(PlayerWin, COLOR_PAIR(CLR_P_RED));
      end;
      Inc(X, N);

      N := BarWidth - LevelR;
      if N > 0 then
      begin
        Line := '';
        for i := 1 to N do Line := Line;/// + ' ';
        mvwaddstr(PlayerWin, 15, X, PAnsiChar(AnsiString(Line)));
      end;
    end
    else
    begin
      Line := '';
      for i := 1 to MaxX - 4 do Line := Line;// + ' ';
      mvwaddstr(PlayerWin, 14, 2, PAnsiChar(AnsiString(Line)));
      mvwaddstr(PlayerWin, 15, 2, PAnsiChar(AnsiString(Line)));
    end;
  end;

  wattron(PlayerWin, A_BOLD or COLOR_PAIR(CLR_P_TEXT));
  Line := ' p:Pause  l:Loop  n:Prev  m:Next  v:Viz  Esc:Back ';
  mvwaddstr(PlayerWin, MaxY - 1, 2, PAnsiChar(AnsiString(Line)));
  wattroff(PlayerWin, A_BOLD or COLOR_PAIR(CLR_P_TEXT));

  wnoutrefresh(PlayerWin);
end;


procedure DestroyPlayerUI;
begin
  if PlayerVisible then
  begin
    if PlayerPanel <> nil then
    begin
      hide_panel(PlayerPanel);
      del_panel(PlayerPanel);
      PlayerPanel := nil;
    end;

    if PlayerWin <> nil then
    begin
      delwin(PlayerWin);
      PlayerWin := nil;
    end;

    PlayerVisible := False;
  end;
end;

procedure ShowPlayer;
var
  ScreenY, ScreenX: Longint;
  WinWidth, WinHeight: Integer;
begin
  DestroyPlayerUI;

  getmaxyx(stdscr, ScreenY, ScreenX);

  WinWidth := 70;
  WinHeight := 18;

  if WinWidth > ScreenX - 4 then WinWidth := ScreenX - 4;
  if WinHeight > ScreenY - 4 then WinHeight := ScreenY - 4;

  PlayerWin := newwin(WinHeight, WinWidth,
                      (ScreenY - WinHeight) div 2,
                      (ScreenX - WinWidth) div 2);

  if PlayerWin = nil then
  begin
    PlayerError := 'Failed to create player window';
    PlayerVisible := False;
    Exit;
  end;

  wbkgd(PlayerWin, COLOR_PAIR(CLR_P_BG) or Ord(' '));
  werase(PlayerWin);

  keypad(PlayerWin, TRUE);
  PlayerPanel := new_panel(PlayerWin);
  PlayerVisible := True;
end;


procedure DestroyPlayerAudio;
begin
  if Player <> nil then
  begin
    Player.Free;
    Player := nil;
  end;
end;

procedure HidePlayer;
begin
  DestroyPlayerUI;
  DestroyPlayerAudio;
  PlayerError := '';
end;

procedure LoadAndPlayFile(const FilePath: string);
var
  Data: TBytes;
  Ext: string;
begin
  PlayerError := '';

  try
    DestroyPlayerAudio;

    Ext := ExtractFileExt(FilePath);
    Data := TTuneDecoders.ReadData(FilePath);
    Decoder := TTuneDecoders.OpenData(Data, Ext);

    if Decoder = nil then
    begin
      PlayerError := 'Unsupported format: ' + Ext;
      Exit;
    end;

    Info := Decoder.GetInfo;
    TrackIdx := Info.DefaultTrack;

    Player := TTunePlayer.Create(Decoder);
    Player.SelectTrack(TrackIdx);
    Player.TrackLoop := LoopEnabled;
    Player.SetVolume(80);
    Player.Play;

    CurrentFile := FilePath;
    StartTick := GetTickCount64;

  except
    on E: Exception do
      PlayerError := 'Load error: ' + E.Message;
  end;
end;

function FindNextPlayableFile(CurrentIndex, Direction: Integer): Integer;
var
  i, N, Steps: Integer;
begin
  Result := -1;
  N := Length(FileList);
  if N = 0 then Exit;

  i := CurrentIndex;
  Steps := 0;
  while Steps < N do
  begin
    Inc(i, Direction);
    if i < 0 then i := N - 1;
    if i >= N then i := 0;
    Inc(Steps);

    if (not FileList[i].IsDir) and (i <> CurrentIndex) then
      Exit(i);
  end;
end;

procedure EnsureSelectionVisible(MaxY: Longint);
var
  VisibleRows: Integer;
begin
  VisibleRows := MaxY - 7;
  if VisibleRows < 1 then VisibleRows := 1;

  if SelectedIndex < ScrollOffset then
    ScrollOffset := SelectedIndex
  else if SelectedIndex >= ScrollOffset + VisibleRows then
    ScrollOffset := SelectedIndex - VisibleRows + 1;

  if ScrollOffset < 0 then
    ScrollOffset := 0;
end;

procedure HandleBrowserInput(ch: Integer);
var
  MaxY, MaxX: Longint;
begin
  getmaxyx(BrowserWin, MaxY, MaxX);

  case ch of
    KEY_UP:
      if SelectedIndex > 0 then
      begin
        Dec(SelectedIndex);
        EnsureSelectionVisible(MaxY);
      end;

    KEY_DOWN:
      if SelectedIndex < High(FileList) then
      begin
        Inc(SelectedIndex);
        EnsureSelectionVisible(MaxY);
      end;

    KEY_ENTER, 10:
      if Length(FileList) > 0 then
      begin
        if FileList[SelectedIndex].IsDir then
        begin
          if FileList[SelectedIndex].Name = '..' then
            LoadDirectory(FileList[SelectedIndex].FullPath,
                          LastPathComponent(CurrentDir))
          else
            LoadDirectory(FileList[SelectedIndex].FullPath);

          EnsureSelectionVisible(MaxY);
        end
        else
        begin
          LoadAndPlayFile(FileList[SelectedIndex].FullPath);
          ShowPlayer;
        end;
      end;
  end;
end;

procedure HandlePlayerInput(ch: Integer);
var
  Status: TTunePlayerStatus;
  NewPos, Dur: Double;
  NewTrack, FileIdx: Integer;
begin
  if ch = 27 then
  begin
    HidePlayer;
    Exit;
  end;

  if Player = nil then Exit;

  Status := Player.Status;
  Dur := Status.DurationSeconds;

  case ch of
    Ord('p'), Ord('P'), Ord(' '):
      if Status.State = TTunePlayerState.Playing then
        Player.Pause
      else
        Player.Play;

    Ord('l'), Ord('L'):
      begin
        LoopEnabled := not LoopEnabled;
        Player.TrackLoop := LoopEnabled;
      end;

    Ord('v'), Ord('V'):
      VizEnabled := not VizEnabled;

    KEY_RIGHT:
      begin
        NewPos := Status.Seconds + 5;
        if Dur <= 0 then Exit;
        if NewPos > Dur then NewPos := Dur;
        if NewPos > Status.Seconds then
          Player.Seek(NewPos);
      end;

    KEY_LEFT:
      begin
        NewPos := Status.Seconds - 5;
        if NewPos < 0 then NewPos := 0;
        if NewPos < Status.Seconds then
          Player.Seek(NewPos);
      end;

    Ord('n'), Ord('N'):
      begin
        if Info.TrackCount > 1 then
        begin
          NewTrack := TrackIdx - 1;
          if NewTrack < 0 then
            NewTrack := Info.TrackCount - 1;
          TrackIdx := NewTrack;
          Player.SelectTrack(TrackIdx);
          Player.TrackLoop := LoopEnabled;
          Player.Play;
        end
        else
        begin
          FileIdx := FindNextPlayableFile(SelectedIndex, -1);
          if FileIdx >= 0 then
          begin
            SelectedIndex := FileIdx;
            LoadAndPlayFile(FileList[FileIdx].FullPath);
          end;
        end;
      end;

    Ord('m'), Ord('M'):
      begin
        if Info.TrackCount > 1 then
        begin
          NewTrack := TrackIdx + 1;
          if NewTrack >= Info.TrackCount then
            NewTrack := 0;
          TrackIdx := NewTrack;
          Player.SelectTrack(TrackIdx);
          Player.TrackLoop := LoopEnabled;
          Player.Play;
        end
        else
        begin
          FileIdx := FindNextPlayableFile(SelectedIndex, +1);
          if FileIdx >= 0 then
          begin
            SelectedIndex := FileIdx;
            LoadAndPlayFile(FileList[FileIdx].FullPath);
          end;
        end;
      end;
  end;
end;

var
  ch: Integer;
  LastPaint: QWord;
  ScreenY, ScreenX: Longint;
  WasPlayerVisible: Boolean;
  NewTrack: Integer;
  FileIdx: Integer;

procedure setlocale(cat: integer; p: pChar); cdecl; external clib;

begin
  setlocale(LC_ALL, '');
  initscr();
  cbreak();
  noecho();
  keypad(stdscr, TRUE);
  nodelay(stdscr, TRUE);
  curs_set(0);

  start_color();
  init_pair(CLR_TITLE, COLOR_CYAN, COLOR_BLACK);
  init_pair(CLR_DIR, COLOR_YELLOW, COLOR_BLACK);
  init_pair(CLR_FILE, COLOR_WHITE, COLOR_BLACK);
  init_pair(CLR_SELECT, COLOR_BLACK, COLOR_CYAN);
  init_pair(CLR_STATUS, COLOR_GREEN, COLOR_BLACK);
  init_pair(CLR_INFO, COLOR_CYAN, COLOR_BLACK);

  init_pair(CLR_P_BG, COLOR_WHITE, COLOR_BLUE);
  init_pair(CLR_P_TITLE, COLOR_CYAN, COLOR_BLUE);
  init_pair(CLR_P_TEXT, COLOR_WHITE, COLOR_BLUE);
  init_pair(CLR_P_HILITE, COLOR_YELLOW, COLOR_BLUE);
  init_pair(CLR_P_ERROR, COLOR_RED, COLOR_BLUE);
  init_pair(CLR_P_GREEN, COLOR_GREEN, COLOR_BLUE);
  init_pair(CLR_P_YELLOW, COLOR_YELLOW, COLOR_BLUE);
  init_pair(CLR_P_RED, COLOR_RED, COLOR_BLUE);

  CurrentDir := GetCurrentDir;
  LoadDirectory(CurrentDir);

  getmaxyx(stdscr, ScreenY, ScreenX);
  BrowserWin := newwin(ScreenY, ScreenX, 0, 0);
  keypad(BrowserWin, TRUE);

  PlayerVisible := False;
  Player := nil;
  PlayerPanel := nil;
  PlayerWin := nil;
  LoopEnabled := True;
  VizEnabled := True;
  LastPaint := 0;

  while True do
  begin
    ch := getch();

    if ch <> ERR then
    begin
      if ch = Ord('q') then
        Break;

      if ch = KEY_RESIZE then
      begin
        WasPlayerVisible := PlayerVisible;
        if WasPlayerVisible then
          DestroyPlayerUI;

        delwin(BrowserWin);
        getmaxyx(stdscr, ScreenY, ScreenX);
        BrowserWin := newwin(ScreenY, ScreenX, 0, 0);
        keypad(BrowserWin, TRUE);

        if WasPlayerVisible then
          ShowPlayer;
      end
      else if PlayerVisible then
        HandlePlayerInput(ch)
      else
        HandleBrowserInput(ch);
    end;

    if GetTickCount64 - LastPaint >= 100 then
    begin
      LastPaint := GetTickCount64;

      DrawBrowser;

      if PlayerVisible then
      begin
        DrawPlayer;

        if (Player <> nil) and (Player.Status.State = TTunePlayerState.Finished) then
        begin
          DrawPlayer;
          update_panels();
          doupdate();

          if Info.TrackCount > 1 then
          begin
            NewTrack := TrackIdx + 1;
            if NewTrack >= Info.TrackCount then
              NewTrack := 0;
            TrackIdx := NewTrack;
            Player.SelectTrack(TrackIdx);
            Player.TrackLoop := LoopEnabled;
            Player.Play;
          end
          else
          begin
            FileIdx := FindNextPlayableFile(SelectedIndex, +1);
            if FileIdx >= 0 then
            begin
              SelectedIndex := FileIdx;
              LoadAndPlayFile(FileList[FileIdx].FullPath);
            end
            else
            begin
              HidePlayer;
            end;
          end;
        end;
      end;

      update_panels();
      doupdate();
    end;
  end;

  HidePlayer;
  delwin(BrowserWin);
  endwin();
end.
