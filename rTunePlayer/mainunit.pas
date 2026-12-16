unit mainUnit;

{$mode objfpc}{$H+}

interface

uses
  RetroTune.Decoder, Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls,
  StdCtrls, ComCtrls, Menus, ActnList, StdActns,
  BGRABitmapTypes, BGRATabBar,
  ZXTunePlaylists, ZXTuneList, BGRAPlayerToolbar,

  RetroTune.Player,
  RetroTune.Spectrum,
  ZXSpectrumView,
  PlaylistTabs;

type
  { TForm1 }
  TForm1 = class(TForm)
    FileOpen: TFileOpen;
    ActionList: TActionList;
    FileAdd: TFileOpen;
    FilesMnu: TMenuItem;
    FilesMenuOpen: TMenuItem;
    FilesMenuAdd: TMenuItem;
    MenuItemAbout: TMenuItem;
    Separator1: TMenuItem;
    PlayerBar: TBGRAPlayerToolbar;
    MainMenu: TMainMenu;
    MenuItem1: TMenuItem;
    StatusBar1: TStatusBar;
    Notebook1: TNotebook;
    VisPanel: TPanel;
    PnlPlayBack: TPanel;
    TabList: TBGRATabBar;
    Button1: TButton;
    OpenDialog1: TOpenDialog;
    PnlList: TPanel;
    TrackBar1: TTrackBar;

    ZXSpectrumView1: TZXSpectrumView;

    procedure Button1Click(Sender: TObject);
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure TrackBar1Change(Sender: TObject);
    procedure MenuOpenPlaylistClick(Sender: TObject);
    procedure UpdateTimerTimer(Sender: TObject);

    procedure PlayerBarButtonClick(Sender: TObject; AButton: TPlayerButton);
    procedure PlayerBarPositionChange(Sender: TObject; APosition: Integer);
    procedure PlayerBarVolumeChange(Sender: TObject; AVolume: Integer);

  private
    FInGoNext: Boolean;
    FInLoadAndPlay: Boolean;

    FPlayer: TTunePlayer;
    FUpdateTimer: TTimer;
    FLastState: TTunePlayerState;
    FLastVisualState: TTunePlayerState;

    FPlayingTab: TPlaylistTab;
    FPlaylistTabs: TPlaylistTabs;

    FOpenPlaylistDialog: TOpenDialog;

    FUpdatingToolbar: Boolean;

    { --- Модальные диалоги: заморозка таймера --- }
    FModalUpdateDepth: Integer;
    FUpdateTimerWasEnabled: Boolean;
    procedure BeginModalUpdate;
    procedure EndModalUpdate;

    { --- Обработчики событий TPlaylistTabs --- }
    procedure PlaylistTabsTabAdd(Sender: TObject; ATab: TPlaylistTab);
    procedure PlaylistTabsTabClose(Sender: TObject; ATab: TPlaylistTab;
      var AllowClose: Boolean);
    procedure PlaylistTabsActiveChanged(Sender: TObject; ATab: TPlaylistTab);
    procedure PlaylistTabsTrackDblClick(Sender: TObject; ATab: TPlaylistTab;
      const FileName: string; TrackIndex: Integer);
    procedure PlaylistTabsLoadAllComplete(Sender: TObject);
    procedure PlaylistTabsModalUpdate(Sender: TObject; ABegin: Boolean);

    { --- Плеер --- }
    procedure LoadAndPlay(ATab: TPlaylistTab;
      const AFileName: string; ATrackIndex: Integer;
      AListIndex: Integer = -1);
    procedure GoNext;
    procedure UpdateButtonStates;
    procedure StopPlayer;
    procedure ResetVisualization;
    procedure PushVisualization;

    { --- Плейлисты --- }
    procedure OpenPlaylist(const AFileName: string);
    procedure OnPlaylistProgress(Sender: TObject; Current, Total: Integer;
      const FileName: string);
    procedure SaveOpenDialogFilters(const AFileName: string);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  Form1: TForm1;

implementation
uses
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
{$R *.lfm}

constructor TForm1.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FPlayingTab := nil;
  FPlayer := nil;
  FLastState := TTunePlayerState.Stopped;
  FLastVisualState := TTunePlayerState.Stopped;
  FUpdatingToolbar := False;
  FModalUpdateDepth := 0;
  FUpdateTimerWasEnabled := False;
end;

destructor TForm1.Destroy;
begin
  if FUpdateTimer <> nil then
    FUpdateTimer.Enabled := False;
  FreeAndNil(FPlayer);
  FreeAndNil(FPlaylistTabs);
  FreeAndNil(FOpenPlaylistDialog);
  inherited Destroy;
end;

procedure TForm1.FormCreate(Sender: TObject);
begin
  DoubleBuffered := True;

  ZXSpectrumView1.Style := ssBars;
  ZXSpectrumView1.ShowPeaks := True;
  ZXSpectrumView1.PeakHoldFrames := 12;
  ZXSpectrumView1.Attack := 0.85;
  ZXSpectrumView1.Release := 0.38;
  ZXSpectrumView1.Enabled := True;
  ZXSpectrumView1.BackgroundColor := $434343;

  PlayerBar.Buttons := [pbPrev, pbPlayPause, pbStop, pbNext,
    pbShuffle, pbRepeat];

  PlayerBar.ShowPositionSlider := True;
  PlayerBar.ShowVolumeSlider := True;
  PlayerBar.Volume := 0.8;
  PlayerBar.Playing := False;
  PlayerBar.Duration := 0;
  PlayerBar.Position := 0;
  PlayerBar.OnButtonClick := @PlayerBarButtonClick;
  PlayerBar.OnPositionChange := @PlayerBarPositionChange;
  PlayerBar.OnVolumeChange := @PlayerBarVolumeChange;

  PlayerBar.ApplySystemColors;

  PlayerBar.CanPlay := False;
  PlayerBar.CanPrev := False;
  PlayerBar.CanNext := False;

  FInGoNext := False;
  FInLoadAndPlay := False;

  TabList.ApplySystemColors;

  FUpdateTimer := TTimer.Create(Self);
  FUpdateTimer.Interval := 33;
  FUpdateTimer.OnTimer := @UpdateTimerTimer;
  FUpdateTimer.Enabled := True;

  FOpenPlaylistDialog := TOpenDialog.Create(Self);
  FOpenPlaylistDialog.Filter :=
    'XSPF Playlists (*.xspf)|*.xspf|' +
    'XML Playlists (*.xml)|*.xml|' +
    'ZX Spectrum SCE Playlist (*.*)|*.*|' +
    'All files (*.*)|*.*';
  FOpenPlaylistDialog.Options := [ofFileMustExist, ofEnableSizing];
  FOpenPlaylistDialog.Title := 'Открыть плейлист';

  if Assigned(MenuItem1) then
  begin
    MenuItem1.Caption := 'Открыть плейлист...';
    MenuItem1.OnClick := @MenuOpenPlaylistClick;
  end;

  { Регистрация форматов происходит автоматически в initialization
    соответствующих unit'ов-декодеров (TTuneDecoders). }

  FPlaylistTabs := TPlaylistTabs.Create(Self, TabList, Notebook1);
  FPlaylistTabs.OnTabAdd := @PlaylistTabsTabAdd;
  FPlaylistTabs.OnTabClose := @PlaylistTabsTabClose;
  FPlaylistTabs.OnActiveChanged := @PlaylistTabsActiveChanged;
  FPlaylistTabs.OnTrackDblClick := @PlaylistTabsTrackDblClick;
  FPlaylistTabs.OnLoadAllComplete := @PlaylistTabsLoadAllComplete;
  FPlaylistTabs.OnModalUpdate := @PlaylistTabsModalUpdate;

  FPlaylistTabs.AddTab('Playlist 1');
  UpdateButtonStates;

end;

procedure TForm1.FormDestroy(Sender: TObject);
begin
  FUpdateTimer.Enabled := False;
  FreeAndNil(FPlayer);
end;

{ --- Модальные диалоги --- }

procedure TForm1.BeginModalUpdate;
begin
  if FUpdateTimer = nil then Exit;
  Inc(FModalUpdateDepth);
  if FModalUpdateDepth = 1 then
  begin
    FUpdateTimerWasEnabled := FUpdateTimer.Enabled;
    FUpdateTimer.Enabled := False;
    ResetVisualization;
  end;
end;

procedure TForm1.EndModalUpdate;
begin
  if FUpdateTimer = nil then Exit;
  if FModalUpdateDepth > 0 then
    Dec(FModalUpdateDepth);
  if FModalUpdateDepth = 0 then
    FUpdateTimer.Enabled := FUpdateTimerWasEnabled;
end;

procedure TForm1.PlaylistTabsModalUpdate(Sender: TObject; ABegin: Boolean);
begin
  if ABegin then BeginModalUpdate else EndModalUpdate;
end;

{ --- События TPlaylistTabs --- }

procedure TForm1.PlaylistTabsTabAdd(Sender: TObject; ATab: TPlaylistTab);
begin
  UpdateButtonStates;
end;

procedure TForm1.PlaylistTabsTabClose(Sender: TObject; ATab: TPlaylistTab;
  var AllowClose: Boolean);
begin
  if ATab = FPlayingTab then
  begin
    StopPlayer;
    FPlayingTab := nil;
    FLastVisualState := TTunePlayerState.Stopped;
  end;
  AllowClose := True;
end;

procedure TForm1.PlaylistTabsActiveChanged(Sender: TObject; ATab: TPlaylistTab);
begin
  UpdateButtonStates;
end;

procedure TForm1.PlaylistTabsTrackDblClick(Sender: TObject; ATab: TPlaylistTab;
  const FileName: string; TrackIndex: Integer);
begin
  if ATab = nil then Exit;
  LoadAndPlay(ATab, FileName, TrackIndex, ATab.TuneList.ItemIndex);
end;

procedure TForm1.PlaylistTabsLoadAllComplete(Sender: TObject);
begin
  Button1.Enabled := True;
  UpdateButtonStates;
end;

{ --- Плеер --- }

procedure TForm1.UpdateButtonStates;
var
  List: TZXTuneList;
  HasTrack: Boolean;
  Cnt, Idx: Integer;
begin
  List := nil;
  if FPlayingTab <> nil then
    List := FPlayingTab.TuneList;

  HasTrack := Assigned(FPlayer) and Assigned(List) and (List.Count > 0);

  PlayerBar.CanPlay := HasTrack;

  if not HasTrack then
  begin
    PlayerBar.CanPrev := False;
    PlayerBar.CanNext := False;
    Exit;
  end;

  Cnt := List.Count;
  Idx := List.PlayingItemIndex;

  PlayerBar.CanPrev := Idx > 0;
  PlayerBar.CanNext := Idx < Cnt - 1;
end;

procedure TForm1.ResetVisualization;
var
  Bands: TTuneSpectrum;
begin
  ZXSpectrumView1.Reset;
  Bands := Default(TTuneSpectrum);
  if (FPlayingTab <> nil) and (FPlayingTab.TuneList <> nil) then
    FPlayingTab.TuneList.UpdatePlayingBands(Bands);
end;

procedure TForm1.StopPlayer;
begin
  if FPlayer <> nil then
    FPlayer.Stop;
  ResetVisualization;
  FLastState := TTunePlayerState.Stopped;
  FLastVisualState := TTunePlayerState.Stopped;

  FUpdatingToolbar := True;
  try
    PlayerBar.Playing := False;
    PlayerBar.Position := 0;
  finally
    FUpdatingToolbar := False;
  end;

  UpdateButtonStates;
end;

procedure TForm1.GoNext;
var
  List: TZXTuneList;
begin
  if FInGoNext then Exit;
  FInGoNext := True;
  try
    if FPlayingTab = nil then Exit;
    List := FPlayingTab.TuneList;
    if List = nil then Exit;

    StopPlayer;

    List.Next;
    List.ShowPlayingViz := True;
    Caption := 'Count of list = ' + IntToStr(List.Count - 1);
  finally
    FInGoNext := False;
    UpdateButtonStates;
  end;
end;

procedure TForm1.LoadAndPlay(ATab: TPlaylistTab;
  const AFileName: string; ATrackIndex: Integer; AListIndex: Integer);
var
  OldTab: TPlaylistTab;
  Decoder: ITuneDecoder;
  Info: TTuneInfo;
  //Data: TBytes;
  //Ext: string;
begin
  if FInLoadAndPlay then Exit;
  if ATab = nil then Exit;
  FInLoadAndPlay := True;
  try
    try
     // Ext := ExtractFileExt(AFileName);
     // Data := TTuneDecoders.ReadData(AFileName);
     // Decoder := TTuneDecoders.OpenData(Data, Ext);
     Decoder := TTuneDecoders.Open(AFileName);
    except
      on E: Exception do
      begin
        BeginModalUpdate;
        try
          ShowMessage('Ошибка загрузки: ' + E.Message);
        finally
          EndModalUpdate;
        end;
        Exit;
      end;
    end;

    if Decoder = nil then Exit;

    Info := Decoder.GetInfo;

    if (ATrackIndex < 0) or (ATrackIndex >= Info.TrackCount) then
      ATrackIndex := Info.DefaultTrack;

    if FPlayer <> nil then
    begin
      FPlayer.Stop;
      FreeAndNil(FPlayer);
    end;

    FPlayer := TTunePlayer.Create(Decoder);
    FPlayer.TrackLoop := PlayerBar.RepeatOn;
    FPlayer.SetVolume(PlayerBar.VolumePercent);
    FPlayer.SelectTrack(ATrackIndex);

    OldTab := FPlayingTab;
    FPlayingTab := ATab;
    FPlaylistTabs.PlayingTab := ATab;

    if (OldTab <> nil) and (OldTab <> ATab) then
      OldTab.TuneList.ClearPlayingItem;

    ATab.TuneList.ShowPlayingViz := True;

    if AListIndex >= 0 then
      ATab.TuneList.SetPlayingItemByIndex(AListIndex)
    else if ATab.TuneList.PlayingItemIndex < 0 then
      ATab.TuneList.SetPlayingItem(AFileName, ATrackIndex);

    FPlayer.Play;
    FLastState := TTunePlayerState.Playing;
    FLastVisualState := TTunePlayerState.Playing;

    FUpdatingToolbar := True;
    try
      PlayerBar.Playing := True;
      PlayerBar.Position := 0;
      if FPlayer.Status.DurationSeconds >= 0 then
        PlayerBar.Duration := Round(FPlayer.Status.DurationSeconds * 1000)
      else
        PlayerBar.Duration := 0;
    finally
      FUpdatingToolbar := False;
    end;

    UpdateButtonStates;
  finally
    FInLoadAndPlay := False;
  end;
end;

procedure TForm1.PushVisualization;
var
  PCM: TTunePCMWindow;
  StereoPCM: TTuneStereoWindow;
  Rate: Integer;
  Bands: TTuneSpectrum;
  State: TTunePlayerState;
begin
  if FPlayer = nil then Exit;

  State := FPlayer.Status.State;

  if State <> TTunePlayerState.Playing then
  begin
    if FLastVisualState = TTunePlayerState.Playing then
      ResetVisualization;
    FLastVisualState := State;
    Exit;
  end;

  FLastVisualState := State;

  FPlayer.GetStereoVisualization(StereoPCM, Rate);

  if VisPanel.Visible then
    ZXSpectrumView1.UpdateSamples(StereoPCM, Rate);

  FPlayer.GetVisualization(PCM, Rate);
  Bands := Default(TTuneSpectrum);
  AnalyzeSpectrum(PCM, Rate, Bands);
  if (FPlayingTab <> nil) and (FPlayingTab.TuneList <> nil) then
    FPlayingTab.TuneList.UpdatePlayingBands(Bands);
end;

procedure TForm1.UpdateTimerTimer(Sender: TObject);
var
  State: TTunePlayerStatus;
  WasPlaying: Boolean;
begin
  if FPlayer = nil then
  begin
    if FLastState <> TTunePlayerState.Stopped then
    begin
      ResetVisualization;
      FUpdatingToolbar := True;
      try
        PlayerBar.Playing := False;
        PlayerBar.Position := 0;
        PlayerBar.Duration := 0;
      finally
        FUpdatingToolbar := False;
      end;
      FLastState := TTunePlayerState.Stopped;
      FLastVisualState := TTunePlayerState.Stopped;
    end;
    UpdateButtonStates;
    Exit;
  end;

  State := FPlayer.Status;

  if not PlayerBar.IsDraggingPosition then
  begin
    FUpdatingToolbar := True;
    try
      PlayerBar.Playing := (State.State = TTunePlayerState.Playing);
      if State.DurationSeconds >= 0 then
        PlayerBar.Duration := Round(State.DurationSeconds * 1000)
      else
        PlayerBar.Duration := 0;
      PlayerBar.Position := Round(State.Seconds * 1000);
    finally
      FUpdatingToolbar := False;
    end;
  end;

  PushVisualization;

  WasPlaying := (FLastState = TTunePlayerState.Playing);

  if (State.State = TTunePlayerState.Finished) and WasPlaying then
  begin
    FLastState := State.State;
    GoNext;
    Exit;
  end;

  if (State.State = TTunePlayerState.Stopped) and WasPlaying then
  begin
    if FPlayingTab <> nil then
      FPlayingTab.TuneList.ClearPlayingItem;
    FUpdatingToolbar := True;
    try
      PlayerBar.Playing := False;
    finally
      FUpdatingToolbar := False;
    end;
  end;

  FLastState := State.State;

  UpdateButtonStates;
end;

procedure TForm1.PlayerBarButtonClick(Sender: TObject; AButton: TPlayerButton);
begin
  case AButton of
    pbPlayPause:
      begin
        if FPlayer = nil then Exit;
        if FPlayer.Status.State = TTunePlayerState.Playing then
        begin
          FPlayer.Pause;
          ResetVisualization;
          FLastVisualState := TTunePlayerState.Paused;
        end
        else
          FPlayer.Play;
        FLastState := FPlayer.Status.State;
      end;

    pbStop:
      begin
        StopPlayer;
        if FPlayingTab <> nil then
          FPlayingTab.TuneList.ClearPlayingItem;
      end;

    pbPrev:
      begin
        if FPlayingTab = nil then Exit;
        FPlayingTab.TuneList.Previous;
      end;

    pbNext:
      GoNext;

    pbShuffle:
      begin
        { TODO: логика shuffle — на будущее. }
      end;

    pbRepeat:
      begin
        if FPlayer <> nil then
          FPlayer.TrackLoop := PlayerBar.RepeatOn;
      end;

    pbMute:
      begin
        if FPlayer = nil then Exit;
        if PlayerBar.Muted then
          FPlayer.SetVolume(0)
        else
          FPlayer.SetVolume(PlayerBar.VolumePercent);
      end;
  end;
end;

procedure TForm1.PlayerBarPositionChange(Sender: TObject; APosition: Integer);

begin
  if FPlayer = nil then Exit;
  if FUpdatingToolbar then Exit;
  FPlayer.Seek(APosition / 1000.0);
end;

procedure TForm1.PlayerBarVolumeChange(Sender: TObject; AVolume: Integer);
begin
  if FPlayer = nil then Exit;
  if FUpdatingToolbar then Exit;
  FPlayer.SetVolume(AVolume);
end;

{ --- Файлы / плейлисты --- }

procedure TForm1.Button1Click(Sender: TObject);
var
  I: Integer;
  Files: array of string;
  Tab: TPlaylistTab;
  Ext: string;
  ChosenPlaylist: string;
begin
  Tab := FPlaylistTabs.ActiveTab;
  if Tab = nil then Exit;

  OpenDialog1.Filter := TTuneDecoders.DialogFilter;
  SaveOpenDialogFilters(ExtractFilePath(ParamStr(0)) + 'decoders.txt');
  ChosenPlaylist := '';

  BeginModalUpdate;
  try
    if not OpenDialog1.Execute then
      Exit;

    if OpenDialog1.Files.Count = 1 then
    begin
      Ext := LowerCase(ExtractFileExt(OpenDialog1.Files[0]));
      if (Ext = '.xspf') or (Ext = '.xml') then
      begin
        ChosenPlaylist := OpenDialog1.Files[0];
        Exit;
      end;
    end;

    Button1.Enabled := False;
    Files := nil;
    SetLength(Files, OpenDialog1.Files.Count);
    for I := 0 to OpenDialog1.Files.Count - 1 do
      Files[I] := OpenDialog1.Files[I];
    Tab.TuneList.AddFilesAsync(Files);
  finally
    EndModalUpdate;
  end;

  if ChosenPlaylist <> '' then
    OpenPlaylist(ChosenPlaylist);

  UpdateButtonStates;
end;

procedure TForm1.TrackBar1Change(Sender: TObject);
begin
  ZXSpectrumView1.Style := TZXSpectrumStyle(Integer(Trunc(TrackBar1.Position)));
end;

procedure TForm1.MenuOpenPlaylistClick(Sender: TObject);
var
  Chosen: string;
begin
  Chosen := '';
  BeginModalUpdate;
  try
    if FOpenPlaylistDialog.Execute then
      Chosen := FOpenPlaylistDialog.FileName;
  finally
    EndModalUpdate;
  end;

  if Chosen <> '' then
    OpenPlaylist(Chosen);
end;

procedure TForm1.OpenPlaylist(const AFileName: string);
var
  Tab: TPlaylistTab;
  Res: TPlaylistLoadResult;
begin
  Tab := FPlaylistTabs.ActiveTab;
  if Tab = nil then Exit;

  Screen.Cursor := crHourGlass;
  try
    Tab.TuneList.BeginUpdate;
    try
      Tab.TuneList.ClearList;
      Res := TPlaylistManager.LoadTo(
        AFileName,
        Tab.TuneList,
        True,
        @OnPlaylistProgress
      );
    finally
      Tab.TuneList.EndUpdate;
    end;
  finally
    Screen.Cursor := crDefault;
  end;

  if not Res.Success then
  begin
    BeginModalUpdate;
    try
      ShowMessage('Не удалось загрузить плейлист: ' + Res.ErrorMsg);
    finally
      EndModalUpdate;
    end;
  end
  else
    Caption := Format('Загружено треков: %d', [Res.TracksLoaded]);

  UpdateButtonStates;
end;

procedure TForm1.OnPlaylistProgress(Sender: TObject; Current, Total: Integer;
  const FileName: string);
begin
  if Total > 0 then
    Caption := Format('Загрузка плейлиста: %d / %d', [Current, Total])
  else
    Caption := Format('Загрузка плейлиста: %d', [Current]);
  Application.ProcessMessages;
end;

procedure TForm1.SaveOpenDialogFilters(const AFileName: string);
var
  SL: TStringList;
  Parts: TStringList;
  I: Integer;
begin
  SL := TStringList.Create;
  Parts := TStringList.Create;
  try
    { OpenDialog1.Filter имеет вид:
      'Name1|*.ext1|Name2|*.ext2|...' }
    Parts.Delimiter := '|';
    Parts.StrictDelimiter := True;
    Parts.DelimitedText := OpenDialog1.Filter;

    I := 0;
    while I + 1 < Parts.Count do
    begin
      SL.Add(Parts[I] + '|' + Parts[I + 1]);
      Inc(I, 2);
    end;

    SL.SaveToFile(AFileName);
  finally
    Parts.Free;
    SL.Free;
  end;
end;
end.
