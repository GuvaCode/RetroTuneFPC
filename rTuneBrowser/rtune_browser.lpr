program rtune_browser;

{$mode Delphi}{$H+}
//{$R rtune_raylib.res}
uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  {$IFDEF WINDOWS}Windows,{$ENDIF}
  Classes, SysUtils, CustApp, Math, Dynlibs, font_tool, Amiga.ProTracker,
  raylib, raymath, shaders,
  RetroTune.Decoder,
  RetroTune.Player,
  RetroSpectrumView,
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
  AppTitle = 'RetroTune Browser (Raylib + Shader Viz)';

  ShaderName: array[0..11] of string = (
    'SHADER_CUBE', 'SHADER_MAZUTA', 'SHADER_UV', 'SHADER_CIRCLE', 'SHADER_ECLIPSE', 'SHADER_GRID', 'SHADER_BLINK',
    'SHADER_SPARKING', 'SHADER_SPIRAL', 'SHADER_SURF', 'SHADER_LINES', 'SHADER_SABER'
  );

type
  TFileEntry = record
    Name: string;
    IsDir: Boolean;
    FullPath: string;
  end;

  TFileList = array of TFileEntry;

  { TRayApplication }
  TRayApplication = class(TCustomApplication)
  private
    CurrentDir: string;
    FileList: TFileList;
    SelectedIndex: Integer;
    ScrollOffset: Integer;
    PlayerVisible: Boolean;
    PlayerError: string;

    Player: TTunePlayer;
    Decoder: ITuneDecoder;
    Info: TTuneInfo;
    CurrentFile: string;
    TrackIdx: Integer;
    LoopEnabled: Boolean;

    FIsFullscreen: Boolean;
    FScreenWidth: Integer;
    FScreenHeight: Integer;
    FWindowedWidth: Integer;
    FWindowedHeight: Integer;

    FontSize: Integer;
    LineHeight: Integer;
    DefaultFont: TFont;
    Volume: Integer;
    shader: TShader;
    fftTexture: TTexture2D;
    fftImage: TImage;
    spectrumBytes: array[0..TuneSpectrumBands * 4 - 1] of Byte;

    smoothedSpectrum: array[0..TuneSpectrumBands - 1] of Single;

    iResolutionLocation, iChannel0Location, iTimeLocation: Integer;
    iResolution: TVector3;
    currentTime: Single;
    CurrentShaderIndex: Integer;
    ShowShader: Boolean;
    SpectrumView: TRetroSpectrumView;

  protected
    procedure DoRun; override;

    procedure LoadDirectory(const Path: string; const SelectName: string = '');
    function IsSupportedFile(const FileName: string): Boolean;
    function LastPathComponent(const Path: string): string;
    function FindNextPlayableFile(CurrentIndex, Direction: Integer): Integer;
    function IsRootDirectory(const Path: string): Boolean;
    procedure LoadAndPlayFile(const FilePath: string);
    procedure HidePlayer;

    procedure DrawBackgroundShader;
    procedure DrawBrowser;
    procedure DrawPlayer;
    procedure DrawSpectrumPanel;

    procedure HandleInput;
    procedure LoadCurrentShader;

    procedure ToggleFullscreen;

    function TruncateText(const text: string; maxWidth: Single): string;
    procedure DrawTextSafe(const text: string; posX, posY: Integer; maxWidth: Single; color: TColorB);
  public
    constructor Create(TheOwner: TComponent); override;
    destructor Destroy; override;
  end;

{ TRayApplication }

constructor TRayApplication.Create(TheOwner: TComponent);
begin
  inherited Create(TheOwner);

  FWindowedWidth := 800;
  FWindowedHeight := 600;
  FScreenWidth := FWindowedWidth;
  FScreenHeight := FWindowedHeight;

  InitWindow(FScreenWidth, FScreenHeight, AppTitle);
  SetWindowState(FLAG_WINDOW_RESIZABLE or FLAG_WINDOW_ALWAYS_RUN OR FLAG_MSAA_4X_HINT OR FLAG_WINDOW_HIGHDPI {OR FLAG_VSYNC_HINT});
  SetWindowMinSize(800,600);

  SetTargetFPS(60);

  FontSize := 18;
  LineHeight := 20;

  LoadFontWithPreset(DefaultFont, 'CHAKRAPETCH-REGULAR', FontSize, 3);

  CurrentDir := GetCurrentDir;
  LoadDirectory(CurrentDir);

  FIsFullscreen:= False;

  PlayerVisible := False;
  Player := nil;
  LoopEnabled := True;
  PlayerError := '';
  CurrentShaderIndex := 0;
  ShowShader := true;
  FillChar(smoothedSpectrum, SizeOf(smoothedSpectrum), 0);

  fftImage.data    := GetMem(TuneSpectrumBands * 4);
  fftImage.width   := TuneSpectrumBands;
  fftImage.height  := 1;
  fftImage.mipmaps := 1;
  fftImage.format  := PIXELFORMAT_UNCOMPRESSED_R8G8B8A8;
  FillChar(fftImage.data^, TuneSpectrumBands * 4, 0);

  fftTexture := LoadTextureFromImage(fftImage);
  SetTextureWrap(fftTexture, TEXTURE_WRAP_CLAMP);
  SetTextureFilter(fftTexture, TEXTURE_FILTER_BILINEAR);

  iResolution.x := GetScreenWidth();
  iResolution.y := GetScreenHeight();
  iResolution.z := 1.0;

  LoadCurrentShader;

  SpectrumView := TRetroSpectrumView.Create;
  SpectrumView.Style := ssBars;

  Volume := 80;
end;

procedure TRayApplication.DoRun;
var
  Status: TTunePlayerStatus;
  NewTrack, FileIdx: Integer;
  StereoSamples: TTuneStereoWindow;
  MixedSamples: TTunePCMWindow;
  SampleRate: Integer;
  Bands: TTuneSpectrum;
  i: Integer;
  rawValue, targetValue: Single;
begin
  while not WindowShouldClose do
  begin
    HandleInput;

    if IsWindowResized then
    begin
      FScreenWidth := GetScreenWidth();
      FScreenHeight := GetScreenHeight();
      LoadCurrentShader;
    end;

    if PlayerVisible and (Player <> nil) then
    begin
      Status := Player.Status;
      Player.SetVolume(Volume);
      if Status.State = TTunePlayerState.Finished then
      begin
        if Info.TrackCount > 1 then
        begin
          NewTrack := TrackIdx + 1;
          if NewTrack >= Info.TrackCount then NewTrack := 0;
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
            HidePlayer;
        end;
      end;
    end;

    if Player <> nil then
    begin
      Player.GetStereoVisualization(StereoSamples, SampleRate);
      SpectrumView.UpdateSamples(StereoSamples, SampleRate);

      for i := 0 to TuneFFTSize - 1 do
        MixedSamples[i] := (StereoSamples.Left[i] + StereoSamples.Right[i]) * 0.5;

      AnalyzeSpectrum(MixedSamples, SampleRate, Bands);

      for i := 0 to TuneSpectrumBands - 1 do
      begin
        rawValue := Bands[i];
        targetValue := smoothedSpectrum[i];

        if rawValue > targetValue then
          targetValue := targetValue + (rawValue - targetValue) * 0.4
        else
          targetValue := targetValue + (rawValue - targetValue) * 0.1;

        smoothedSpectrum[i] := targetValue;

        spectrumBytes[i * 4 + 0] := Round(smoothedSpectrum[i] * 255.0);
        spectrumBytes[i * 4 + 1] := Round(smoothedSpectrum[i] * 128.0);
        spectrumBytes[i * 4 + 2] := 0;
        spectrumBytes[i * 4 + 3] := 255;
      end;

      UpdateTexture(fftTexture, @spectrumBytes);
    end
    else
    begin
      for i := 0 to TuneSpectrumBands - 1 do
      begin
        if smoothedSpectrum[i] > 0.01 then
          smoothedSpectrum[i] := smoothedSpectrum[i] * 0.9
        else
          smoothedSpectrum[i] := 0.0;

        spectrumBytes[i * 4 + 0] := Round(smoothedSpectrum[i] * 255.0);
        spectrumBytes[i * 4 + 1] := Round(smoothedSpectrum[i] * 128.0);
        spectrumBytes[i * 4 + 2] := 0;
        spectrumBytes[i * 4 + 3] := 255;
      end;
      UpdateTexture(fftTexture, @spectrumBytes);
    end;

    currentTime := GetTime();
    if (shader.id > 0) and (iTimeLocation >= 0) then
      SetShaderValue(shader, iTimeLocation, @currentTime, SHADER_UNIFORM_FLOAT);

    BeginDrawing();
      if ShowShader then
        DrawBackgroundShader;
      DrawRectangle(0, 0, GetScreenWidth(), GetScreenHeight(), Fade(BLACK, 0.65));

      DrawBrowser;

      if PlayerVisible then
      begin
        DrawSpectrumPanel;
        DrawPlayer;
      end;
    EndDrawing();
  end;
  Terminate;
end;

destructor TRayApplication.Destroy;
begin
  SpectrumView.Free;
  HidePlayer;
  UnloadShader(shader);
  UnloadTexture(fftTexture);
  if fftImage.data <> nil then
  begin
    FreeMem(fftImage.data);
    fftImage.data := nil;
  end;

  FileList := nil;
  CurrentDir := '';
  PlayerError := '';

  CloseWindow();
  TraceLog(LOG_INFO, 'RetroTune Browser closed.');
  inherited Destroy;
end;

function TRayApplication.TruncateText(const text: string; maxWidth: Single): string;
var
  i: Integer;
  tempText: string;
  measure: TVector2;
  utf8Result, utf8Temp: UTF8String;
begin
  Result := text;

  utf8Result := UTF8String(Result);
  measure := MeasureTextEx(DefaultFont, PAnsiChar(utf8Result), FontSize, 1.0);
  if measure.x <= maxWidth then Exit;

  for i := Length(text) downto 1 do
  begin
    tempText := Copy(text, 1, i) + '...';
    utf8Temp := UTF8String(tempText);
    measure := MeasureTextEx(DefaultFont, PAnsiChar(utf8Temp), FontSize, 1.0);
    if measure.x <= maxWidth then
    begin
      Result := tempText;
      Exit;
    end;
  end;
  Result := '...';
end;

procedure TRayApplication.DrawTextSafe(const text: string; posX, posY: Integer; maxWidth: Single; color: TColorB);
var
  drawStr: string;
  pos: TVector2;
  utf8Str: UTF8String;
begin
  if maxWidth > 0.0 then
    drawStr := TruncateText(text, maxWidth)
  else
    drawStr := text;

  pos.x := posX;
  pos.y := posY;

  utf8Str := UTF8String(drawStr);
  DrawTextEx(DefaultFont, PAnsiChar(utf8Str), pos, FontSize, 1.0, color);
end;

procedure TRayApplication.LoadCurrentShader;
begin
  if shader.id > 0 then UnloadShader(shader);

  iResolution.x := GetScreenWidth;
  iResolution.y := GetScreenHeight;
  iResolution.z := 1.0;

  case CurrentShaderIndex of
    0: shader := LoadShaderFromMemory(nil, SHADER_CUBE);
    1: shader := LoadShaderFromMemory(nil, SHADER_MAZUTA);
    2: shader := LoadShaderFromMemory(nil, SHADER_UV);
    3: shader := LoadShaderFromMemory(nil, SHADER_CIRCLE);
    4: shader := LoadShaderFromMemory(nil, SHADER_ECLIPSE);
    5: shader := LoadShaderFromMemory(nil, SHADER_GRID);
    6: shader := LoadShaderFromMemory(nil, SHADER_BLINK);
    7: shader := LoadShaderFromMemory(nil, SHADER_SPARKING);
    8: shader := LoadShaderFromMemory(nil, SHADER_SPIRAL);
    9: shader := LoadShaderFromMemory(nil, SHADER_SURF);
    10: shader := LoadShaderFromMemory(nil, SHADER_LINES);
    11: shader := LoadShaderFromMemory(nil, SHADER_SABER);
  end;

  if shader.id > 0 then
  begin
    iResolutionLocation := GetShaderLocation(shader, 'iResolution');
    iChannel0Location   := GetShaderLocation(shader, 'iChannel0');
    iTimeLocation       := GetShaderLocation(shader, 'iTime');
    if iResolutionLocation >= 0 then
      SetShaderValue(shader, iResolutionLocation, @iResolution, SHADER_UNIFORM_VEC3);
  end;
end;

procedure TRayApplication.ToggleFullscreen;
begin
  FIsFullscreen := not FIsFullscreen;
  if FIsFullscreen then
  begin
    FWindowedWidth := FScreenWidth;
    FWindowedHeight := FScreenHeight;
    SetWindowState(FLAG_WINDOW_UNDECORATED or FLAG_BORDERLESS_WINDOWED_MODE);
    SetWindowSize(GetMonitorWidth(GetCurrentMonitor()), GetMonitorHeight(GetCurrentMonitor()));
  end
  else
  begin
    ClearWindowState(FLAG_WINDOW_UNDECORATED or FLAG_BORDERLESS_WINDOWED_MODE);
    SetWindowSize(FWindowedWidth, FWindowedHeight);
  end;
  LoadCurrentShader;
end;

procedure TRayApplication.DrawBackgroundShader;
begin
  if shader.id > 0 then
  begin
    BeginShaderMode(shader);
    if iChannel0Location >= 0 then
      SetShaderValueTexture(shader, iChannel0Location, fftTexture);
    DrawRectangle(0, 0, GetScreenWidth(), GetScreenHeight(), WHITE);
    EndShaderMode();
  end
  else
    ClearBackground(DARKGRAY);
end;

function TRayApplication.LastPathComponent(const Path: string): string;
var P: string;
begin
  P := Path;
  while (Length(P) > 1) and (P[Length(P)] = DirectorySeparator) do
    P := Copy(P, 1, Length(P) - 1);
  Result := ExtractFileName(P);
end;

function TRayApplication.IsSupportedFile(const FileName: string): Boolean;
var
  Ext: string;
  Formats: TArray<TTuneFormatInfo>;
  i: Integer;
begin
  Result := False;
  Ext := LowerCase(ExtractFileExt(FileName));
  Formats := TTuneDecoders.SupportedFormats;
  try
    for i := 0 to High(Formats) do
    begin
      if SameText(Ext, Formats[i].Extension) then
      begin
        Result := True;
        Break;
      end;
    end;
  finally
    Formats := nil;
  end;
end;

procedure TRayApplication.LoadDirectory(const Path: string; const SelectName: string = '');
var
  SR: TSearchRec;
  Entry: TFileEntry;
  TempList: TFileList = nil;
  i, j: Integer;
  CleanPath: string;
  {$IFDEF WINDOWS}
  DriveBits: Integer;
  DriveNum: Integer;
  DriveLetter: string;
  {$ENDIF}
begin
  CleanPath := Path;

  if CleanPath = '[DRIVES]' then
  begin
    {$IFDEF WINDOWS}
    CurrentDir := 'My Computer';
    DriveBits := GetLogicalDrives;
    DriveNum := 0;
    while DriveBits > 0 do
    begin
      if (DriveBits and 1) <> 0 then
      begin
        DriveLetter := Chr(Ord('A') + DriveNum) + ':\';
        Entry.Name := DriveLetter;
        Entry.IsDir := True;
        Entry.FullPath := DriveLetter;
        SetLength(TempList, Length(TempList) + 1);
        TempList[High(TempList)] := Entry;
      end;
      Inc(DriveNum);
      DriveBits := DriveBits shr 1;
    end;
    FileList := TempList;
    SelectedIndex := 0;
    ScrollOffset := 0;
    Exit;
    {$ELSE}
    CleanPath := '/';
    {$ENDIF}
  end;

  if CleanPath = '' then
  begin
    {$IFDEF WINDOWS}
    CleanPath := '[DRIVES]';
    {$ELSE}
    CleanPath := '/';
    {$ENDIF}
  end;

  if CleanPath <> '' then
  begin
    while (Length(CleanPath) > 1) and (CleanPath[Length(CleanPath)] = DirectorySeparator) do
      CleanPath := Copy(CleanPath, 1, Length(CleanPath) - 1);
  end;

  CurrentDir := CleanPath;

  if IsRootDirectory(CleanPath) then
  begin
    SetLength(TempList, 1);
    TempList[0].Name := '..';
    TempList[0].IsDir := True;
    {$IFDEF WINDOWS}
    TempList[0].FullPath := '[DRIVES]';
    {$ELSE}
    TempList[0].FullPath := '/';
    {$ENDIF}
  end
  else
  begin
    SetLength(TempList, 1);
    TempList[0].Name := '..';
    TempList[0].IsDir := True;
    TempList[0].FullPath := ExtractFileDir(CleanPath);
  end;

  if FindFirst(CleanPath + DirectorySeparator + '*', faAnyFile - faHidden, SR) = 0 then
  try
    repeat
      if (SR.Name <> '.') and (SR.Name <> '..') then
      begin
        Entry.Name := SR.Name;
        Entry.IsDir := (SR.Attr and faDirectory) <> 0;
        Entry.FullPath := CleanPath + DirectorySeparator + SR.Name;

        if (CleanPath = '/') and (Length(Entry.FullPath) > 1) and (Entry.FullPath[2] = '/') then
          Entry.FullPath := '/' + Copy(Entry.FullPath, 3, MaxInt);

        if Entry.IsDir or IsSupportedFile(Entry.Name) then
        begin
          SetLength(TempList, Length(TempList) + 1);
          TempList[High(TempList)] := Entry;
        end;
      end;
    until FindNext(SR) <> 0;
  finally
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
         ((TempList[i].IsDir = TempList[j].IsDir) and (CompareText(TempList[i].Name, TempList[j].Name) > 0)) then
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
      if FileList[i].IsDir and (FileList[i].Name = SelectName) then
      begin
        SelectedIndex := i;
        Break;
      end;
  end;
end;

function TRayApplication.FindNextPlayableFile(CurrentIndex, Direction: Integer): Integer;
var i, N, Steps: Integer;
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
    if (not FileList[i].IsDir) and (i <> CurrentIndex) then Exit(i);
  end;
end;

function TRayApplication.IsRootDirectory(const Path: string): Boolean;
var
  P: string;
begin
  P := Path;
  while (Length(P) > 1) and (P[Length(P)] = DirectorySeparator) do
    P := Copy(P, 1, Length(P) - 1);

  Result := (P = '') or (P = '/') or (P = '\') or
            ((Length(P) = 2) and (P[2] = ':')) or
            ((Length(P) = 3) and (P[2] = ':') and (P[3] = DirectorySeparator));
end;

procedure TRayApplication.HidePlayer;
begin
  PlayerVisible := False;
  PlayerError := '';
  if Player <> nil then
  begin
    Player.Free;
    Player := nil;
  end;
  Decoder := nil;
end;

procedure TRayApplication.LoadAndPlayFile(const FilePath: string);
begin
  PlayerError := '';
  try
    HidePlayer;
    Decoder := TTuneDecoders.Open(FilePath);

    if Decoder = nil then
    begin
      PlayerError := 'Unsupported format: ' + ExtractFileExt(FilePath);
      PlayerVisible := True;
      Exit;
    end;

    Info := Decoder.GetInfo;
    TrackIdx := Info.DefaultTrack;
    Player := TTunePlayer.Create(Decoder);
    Player.SelectTrack(TrackIdx);
    Player.TrackLoop := LoopEnabled;
    Player.SetVolume(80);
    Player.Play;
    CurrentFile := FilePath; // Сохраняем путь для подсветки в проводнике
    PlayerVisible := True;
  except
    on E: Exception do
    begin
      PlayerError := 'Load error: ' + E.Message;
      PlayerVisible := True;
    end;
  end;
end;

function FormatTime(Sec: Double): string;
var Total, M, S: Integer; SStr: string;
begin
  Total := Trunc(Sec);
  if Total < 0 then Total := 0;
  M := Total div 60;
  S := Total mod 60;
  SStr := IntToStr(S);
  if Length(SStr) < 2 then SStr := '0' + SStr;
  Result := IntToStr(M) + ':' + SStr;
end;

function GetStateName(State: TTunePlayerState): string;
begin
  case State of
    TTunePlayerState.Stopped:  Result := 'STOPPED ';
    TTunePlayerState.Playing:  Result := 'PLAYING ';
    TTunePlayerState.Paused:   Result := 'PAUSED  ';
    TTunePlayerState.Finished: Result := 'FINISHED';
  else Result := 'UNKNOWN '{%H-};
  end;
end;

procedure TRayApplication.DrawBrowser;
var
  i, startY, visibleRows: Integer;
  y: Integer;
  line: string;
  textColor: TColorB;
  maxTextWidth: Single;
begin
  maxTextWidth := GetScreenWidth() - 10.0;

  DrawRectangle(0, 0, GetScreenWidth() , 60, Fade(DARKGRAY, 0.9));

  DrawTextSafe('RetroTune ver 0.1', 25, 10, maxTextWidth, SpectrumView.LeftColor);
  DrawTextSafe('Dir: ' + CurrentDir, 25, 30, maxTextWidth, LIGHTGRAY);

  visibleRows := (GetScreenHeight() - 100) div LineHeight;
  if visibleRows < 1 then visibleRows := 1;

  if SelectedIndex < ScrollOffset then ScrollOffset := SelectedIndex
  else if SelectedIndex >= ScrollOffset + visibleRows then
    ScrollOffset := SelectedIndex - visibleRows + 1;
  if ScrollOffset < 0 then ScrollOffset := 0;

  startY := 70;
  for i := ScrollOffset to High(FileList) do
  begin
    if (i - ScrollOffset) >= visibleRows then Break;
    y := startY + (i - ScrollOffset) * LineHeight;

    // 1. ПОДСВЕТКА ТЕКУЩЕГО ВЫДЕЛЕННОГО ЭЛЕМЕНТА
    if i = SelectedIndex then
    begin
      DrawRectangle(0, y, GetScreenWidth, LineHeight, Fade(CYAN, 0.4));
      textColor := WHITE;
    end
    // 2. ПОДСВЕТКА ТЕКУЩЕГО ПРОИГРЫВАЕМОГО ФАЙЛА (зеленым)
    else if (CurrentFile <> '') and (FileList[i].FullPath = CurrentFile) then
    begin
      DrawRectangle(0, y, GetScreenWidth, LineHeight, Fade(GREEN, 0.3));
      textColor := LIGHTGREEN;
    end
    else if FileList[i].IsDir then
      textColor := ORANGE
    else
      textColor := LIGHTGRAY;

    if FileList[i].IsDir then
      line := '[DIR] ' + FileList[i].Name
    else
      line :=  FileList[i].Name;

    DrawTextSafe(line, 25, y + 2, maxTextWidth, textColor);
  end;

  DrawRectangle(0, GetScreenHeight() - 30, GetScreenWidth(), 30, Fade(DARKGRAY, 0.9));
  // Обновленная строка подсказки с новыми клавишами
  DrawTextSafe(' Up/Dn/Home/End/PgUp/PgDn: Navigate | Enter: Select | ESC: Quit | TAB: Shader | F: Fullscreen', 20, GetScreenHeight() - 25, maxTextWidth, SpectrumView.LeftColor);
end;

procedure TRayApplication.DrawSpectrumPanel;
var
  x, playerY, specY, w, h: Integer;
  SpecRect: TRectangle;
begin
  if not PlayerVisible then Exit;

  w := 640;
  h := 160;
  x := (GetScreenWidth() - w) div 2;

  playerY := (GetScreenHeight() - 490) div 2;
  specY := playerY + 320 + 10;

  DrawRectangle(x, specY, w, h, Fade(DARKBLUE, 0.85));
  DrawRectangleLines(x, specY, w, h, CYAN);

  SpecRect.x := x + 1;
  SpecRect.y := specY + 1;
  SpecRect.width := w - 2;
  SpecRect.height := h - 2;

  SpectrumView.Draw(SpecRect);
end;

procedure TRayApplication.DrawPlayer;
var
  Status: TTunePlayerStatus;
  ProgressPct, BarWidth, Filled: Integer;
  x, y: Integer;
  maxTextWidth: Single;
  line: string;
begin
  if not PlayerVisible then Exit;

  x := (GetScreenWidth() - 640) div 2;
  y := (GetScreenHeight() - 490) div 2;
  maxTextWidth := 600.0;

  DrawRectangle(x, y, 640, 320, Fade(DARKBLUE, 0.85));
  DrawRectangleLines(x, y, 640, 320, CYAN);

  DrawTextSafe('RetroTune Player', x + 20, y + 15, maxTextWidth, CYAN);

  if PlayerError <> '' then
  begin
    DrawTextSafe('ERROR: ' + PlayerError, x + 20, y + 60, maxTextWidth, RED);
    DrawTextSafe('Press BACK to return to browser', x + 20, y + 80, maxTextWidth, LIGHTGRAY);
  end
  else if Player <> nil then
  begin
    Status := Player.Status;

    DrawTextSafe('File  : ' + ExtractFileName(CurrentFile), x + 20, y + 60, maxTextWidth, LIGHTGRAY);
    DrawTextSafe('Title : ' + Info.Title, x + 20, y + 80, maxTextWidth, LIGHTGRAY);
    DrawTextSafe('Artist: ' + Info.Artist, x + 20, y + 100, maxTextWidth, LIGHTGRAY);

    line := 'Track : ' + IntToStr(TrackIdx + 1) + ' / ' + IntToStr(Info.TrackCount);
    DrawTextSafe(line, x + 20, y + 120, maxTextWidth, LIGHTGRAY);

    DrawTextSafe('Details: ' + Info.Details, x + 20, y + 140, maxTextWidth, LIGHTGRAY);
    DrawTextSafe('Status: ' + GetStateName(Status.State), x + 20, y + 170, maxTextWidth, YELLOW);

    if Status.DurationSeconds > 0 then
      ProgressPct := Trunc(Status.Seconds * 100 / Status.DurationSeconds)
    else
      ProgressPct := 0;
    if ProgressPct > 100 then ProgressPct := 100;

    BarWidth := 600;
    Filled := (BarWidth * ProgressPct) div 100;

    DrawRectangle(x + 20, y + 200, BarWidth, 16, GRAY);
    DrawRectangle(x + 20, y + 200, Filled, 16, SpectrumView.BarColor);
    DrawRectangleLines(x + 20, y + 200, BarWidth, 16, LIGHTGRAY);

    line := FormatTime(Status.Seconds) + ' / ' + FormatTime(Status.DurationSeconds) + '  (' + IntToStr(ProgressPct) + '%)';
    DrawTextSafe(line, x + 20, y + 225, maxTextWidth, LIGHTGRAY);

    if LoopEnabled then
      DrawTextSafe('[LOOP: ON ]', x + 540, y + 225, maxTextWidth, YELLOW)
    else
      DrawTextSafe('[LOOP: OFF]', x + 540, y + 225, maxTextWidth, LIGHTGRAY);

    DrawTextSafe('[VOL: ' + IntToStr(Volume)+ ']', x + 540, y + 245, maxTextWidth, LIGHTGRAY);
  end;

  DrawTextSafe('1 - 6: Change visualization | +/-: Volume', x + 20, y + 270, maxTextWidth, LIGHTGRAY);
  DrawTextSafe('P - SPACE: Pause | L: Loop | Left/Right: Seek | N: Prev | M: Next | BACK: return to browser', x + 20, y + 290, maxTextWidth, LIGHTGRAY);
end;

procedure TRayApplication.HandleInput;
var
  Status: TTunePlayerStatus;
  NewPos, Dur: Double;
  NewTrack, FileIdx: Integer;
  visibleRows: Integer;
begin
  visibleRows := (GetScreenHeight() - 100) div LineHeight;
  if visibleRows < 1 then visibleRows := 1;

  // Глобальные клавиши (работают всегда)
  if IsKeyPressed(KEY_TAB) then
  begin
    CurrentShaderIndex := (CurrentShaderIndex + 1) mod Length(ShaderName);
    LoadCurrentShader;
  end;

  if IsKeyPressed(KEY_F) then ToggleFullscreen;
  if IsKeyPressed(KEY_ZERO) then ShowShader := not ShowShader;

  // ============================================================================
  // НАВИГАЦИЯ ПО ПРОВОДНИКУ (РАБОТАЕТ ВСЕГДА, ДАЖЕ ПРИ ВОСПРОИЗВЕДЕНИИ)
  // ============================================================================
  if IsKeyPressed(KEY_UP) or IsKeyPressedRepeat(KEY_UP) then
    if SelectedIndex > 0 then Dec(SelectedIndex);

  if IsKeyPressed(KEY_DOWN) or IsKeyPressedRepeat(KEY_DOWN) then
    if SelectedIndex < High(FileList) then Inc(SelectedIndex);

  // 3. ДОБАВЛЕНА НАВИГАЦИЯ: Home, End, Page Up, Page Down
  if IsKeyPressed(KEY_HOME) then
    SelectedIndex := 0;

  if IsKeyPressed(KEY_END) then
    if Length(FileList) > 0 then SelectedIndex := High(FileList);

  if IsKeyPressed(KEY_PAGE_UP) then
  begin
    Dec(SelectedIndex, visibleRows);
    if SelectedIndex < 0 then SelectedIndex := 0;
  end;

  if IsKeyPressed(KEY_PAGE_DOWN) then
  begin
    Inc(SelectedIndex, visibleRows);
    if Length(FileList) > 0 then
      if SelectedIndex > High(FileList) then SelectedIndex := High(FileList);
  end;

  if IsKeyPressed(KEY_ENTER) then
  begin
    if Length(FileList) > 0 then
    begin
      if FileList[SelectedIndex].IsDir then
      begin
        if FileList[SelectedIndex].Name = '..' then
        begin
          {$IFDEF WINDOWS}
          if FileList[SelectedIndex].FullPath = '[DRIVES]' then
            LoadDirectory('[DRIVES]')
          else
            LoadDirectory(FileList[SelectedIndex].FullPath, LastPathComponent(CurrentDir));
          {$ELSE}
          LoadDirectory(FileList[SelectedIndex].FullPath, LastPathComponent(CurrentDir));
          {$ENDIF}
        end
        else
          LoadDirectory(FileList[SelectedIndex].FullPath);
      end
      else
      begin
        LoadAndPlayFile(FileList[SelectedIndex].FullPath);
      end;
    end;
  end;
         if IsKeyPressed(KEY_BACKSPACE) then
    begin
      HidePlayer;
      Exit;
    end;
  // ============================================================================
  // УПРАВЛЕНИЕ ПЛЕЕРОМ (РАБОТАЕТ ТОЛЬКО ЕСЛИ ПЛЕЕР АКТИВЕН)
  // ============================================================================
  if PlayerVisible and (Player <> nil) then
  begin


    Status := Player.Status;
    Dur := Status.DurationSeconds;

    if IsKeyPressed(KEY_P) or IsKeyPressed(KEY_SPACE) then
      if Status.State = TTunePlayerState.Playing then Player.Pause else Player.Play;

    if IsKeyPressed(KEY_ONE) then SpectrumView.Style := ssBars;
    if IsKeyPressed(KEY_TWO) then SpectrumView.Style := ssBarsPeak;
    if IsKeyPressed(KEY_THREE) then SpectrumView.Style := ssMirror;
    if IsKeyPressed(KEY_FOUR) then SpectrumView.Style := ssStereoBars;
    if IsKeyPressed(KEY_FIVE) then SpectrumView.Style := ssStereoCurve;
    if IsKeyPressed(KEY_SIX) then SpectrumView.Style := ssVUMeters;

    if IsKeyPressed(KEY_EQUAL) then
    begin
      if Volume <= 95 then Volume := Volume + 5;
      Player.SetVolume(Volume);
    end;

    if IsKeyPressed(KEY_MINUS) then
    begin
      if Volume >= 5 then Volume := Volume - 5;
      Player.SetVolume(Volume);
    end;

    if IsKeyPressed(KEY_L) then
    begin
      LoopEnabled := not LoopEnabled;
      Player.TrackLoop := LoopEnabled;
    end;

    if IsKeyPressed(KEY_RIGHT) or IsKeyPressedRepeat(KEY_RIGHT) then
    begin
      NewPos := Status.Seconds + 5;
      if Dur > 0 then
      begin
        if NewPos > Dur then NewPos := Dur;
        if NewPos > Status.Seconds then Player.Seek(NewPos);
      end;
    end;

    if IsKeyPressed(KEY_LEFT) or IsKeyPressedRepeat(KEY_LEFT) then
    begin
      NewPos := Status.Seconds - 5;
      if NewPos < 0 then NewPos := 0;
      if NewPos < Status.Seconds then Player.Seek(NewPos);
    end;

    if IsKeyPressed(KEY_N) then
    begin
      if Info.TrackCount > 1 then
      begin
        NewTrack := TrackIdx - 1;
        if NewTrack < 0 then NewTrack := Info.TrackCount - 1;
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

    if IsKeyPressed(KEY_M) then
    begin
      if Info.TrackCount > 1 then
      begin
        NewTrack := TrackIdx + 1;
        if NewTrack >= Info.TrackCount then NewTrack := 0;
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
  Application: TRayApplication;

begin
  Application := TRayApplication.Create(nil);
  Application.Title := AppTitle;
  Application.Run;
  Application.Free;
end.
