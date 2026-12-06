unit PlaylistTabs;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Contnrs, Forms, Controls, ExtCtrls, StdCtrls, ComCtrls,
  Dialogs, BGRATabBar,
  ZXTuneList;

type
  TPlaylistTab = class;

  TPlaylistTabEvent = procedure(Sender: TObject; ATab: TPlaylistTab) of object;
  TPlaylistTabCloseEvent = procedure(Sender: TObject; ATab: TPlaylistTab;
    var AllowClose: Boolean) of object;
  TPlaylistTabTrackEvent = procedure(Sender: TObject; ATab: TPlaylistTab;
    const FileName: string; TrackIndex: Integer) of object;

  { Уведомление «начинается/заканчивается модальный диалог».
    Владелец (форма) использует его, чтобы заморозить свой таймер
    и погасить визуализацию, пока открыт диалог. }
  TPlaylistTabModalEvent = procedure(Sender: TObject; ABegin: Boolean) of object;

  { Одна вкладка: страница в TNotebook + TZXTuneList + имя. }
  TPlaylistTab = class
  private
    FNotebook: TNotebook;
    FName: string;
    FTuneList: TZXTuneList;
    FPage: TPage;
    FNotebookPageIndex: Integer;
    FOnTrackDblClick: TPlaylistTabTrackEvent;
    FOnLoadAllComplete: TNotifyEvent;
    procedure SetName(const AValue: string);
    procedure TuneListTrackDblClick(Sender: TObject;
      const FileName: string; TrackIndex: Integer);
    procedure TuneListLoadAllComplete(Sender: TObject; Success: Boolean);
  public
    constructor Create(ANotebook: TNotebook; const AName: string);
    destructor Destroy; override;

    { Освобождает TuneList и удаляет страницу из Notebook до уничтожения
      самого объекта. Вызывается из TPlaylistTabs при закрытии вкладки. }
    procedure DetachAndFree;

    property Name: string read FName write SetName;
    property TuneList: TZXTuneList read FTuneList;
    property Page: TPage read FPage;
    property NotebookPageIndex: Integer
      read FNotebookPageIndex write FNotebookPageIndex;

    property OnTrackDblClick: TPlaylistTabTrackEvent
      read FOnTrackDblClick write FOnTrackDblClick;
    property OnLoadAllComplete: TNotifyEvent
      read FOnLoadAllComplete write FOnLoadAllComplete;
  end;

  { Фасад, связывающий TBGRATabBar и TNotebook с набором TPlaylistTab. }
  TPlaylistTabs = class(TComponent)
  private
    FTabBar: TBGRATabBar;
    FNotebook: TNotebook;
    FTabs: TObjectList;            // TPlaylistTab
    FPlayingTab: TPlaylistTab;
    FInReorder: Boolean;

    FOnTabAdd: TPlaylistTabEvent;
    FOnTabClose: TPlaylistTabCloseEvent;
    FOnActiveChanged: TPlaylistTabEvent;
    FOnTrackDblClick: TPlaylistTabTrackEvent;
    FOnLoadAllComplete: TNotifyEvent;
    FOnModalUpdate: TPlaylistTabModalEvent;

    procedure TabBarTabAdd(Sender: TObject);
    procedure TabBarTabClose(Sender: TObject; AIndex: Integer;
      var AllowClose: Boolean);
    procedure TabBarTabChange(Sender: TObject; AIndex: Integer);
    procedure TabBarTabReorder(Sender: TObject; AOldIndex, ANewIndex: Integer);

    procedure TabTrackDblClick(Sender: TObject; ATab: TPlaylistTab;
      const FileName: string; TrackIndex: Integer);
    procedure TabLoadAllComplete(Sender: TObject);

    procedure SetPlayingTab(ATab: TPlaylistTab);
    procedure UpdateActiveFlags;
    procedure UpdatePlayingIndex;
    procedure SyncNotebookToActive;
    procedure UpdateNotebookIndexes;
  public
    constructor Create(AOwner: TComponent; ATabBar: TBGRATabBar;
      ANotebook: TNotebook); reintroduce;
    destructor Destroy; override;

    { Создаёт новую вкладку. AAskName — спросить имя через InputQuery.
      Пока открыт InputQuery, вызывается OnModalUpdate(True/False). }
    function  AddTab(const AName: string; AAskName: Boolean = False): TPlaylistTab;
    procedure CloseTab(ATab: TPlaylistTab);
    procedure Clear;

    function  TabCount: Integer;
    function  TabByIndex(AIndex: Integer): TPlaylistTab;
    function  ActiveTab: TPlaylistTab;
    function  TabByTuneList(AList: TZXTuneList): TPlaylistTab;

    property PlayingTab: TPlaylistTab read FPlayingTab write SetPlayingTab;

    property OnTabAdd: TPlaylistTabEvent
      read FOnTabAdd write FOnTabAdd;
    property OnTabClose: TPlaylistTabCloseEvent
      read FOnTabClose write FOnTabClose;
    property OnActiveChanged: TPlaylistTabEvent
      read FOnActiveChanged write FOnActiveChanged;
    property OnTrackDblClick: TPlaylistTabTrackEvent
      read FOnTrackDblClick write FOnTrackDblClick;
    property OnLoadAllComplete: TNotifyEvent
      read FOnLoadAllComplete write FOnLoadAllComplete;
    property OnModalUpdate: TPlaylistTabModalEvent
      read FOnModalUpdate write FOnModalUpdate;
  end;

implementation



{ ------------------------------ TPlaylistTab ------------------------------ }

constructor TPlaylistTab.Create(ANotebook: TNotebook; const AName: string);
begin
  inherited Create;
  FNotebook := ANotebook;
  FName := AName;

  FNotebookPageIndex := FNotebook.Pages.Add(AName);
  FPage := FNotebook.Page[FNotebookPageIndex];

  FTuneList := TZXTuneList.Create(nil);
  FTuneList.Parent := FPage;
  FTuneList.Align := alClient;
  FTuneList.ApplySystemColors;
  FTuneList.Active := False;
  FTuneList.ShowPlayingViz := False;

  FTuneList.OnTrackDblClick := @TuneListTrackDblClick;
  FTuneList.OnLoadAllComplete := @TuneListLoadAllComplete;
end;

destructor TPlaylistTab.Destroy;
begin
  { Если Destroy вызван напрямую (не через DetachAndFree), освобождаем
    TuneList — но страницу из Notebook уже не удаляем: её владелец мог
    быть уничтожен раньше. }
  if FTuneList <> nil then
  begin
    FTuneList.Parent := nil;
    FreeAndNil(FTuneList);
  end;
  inherited Destroy;
end;

procedure TPlaylistTab.DetachAndFree;
begin
  if FTuneList <> nil then
  begin
    FTuneList.Parent := nil;
    FreeAndNil(FTuneList);
  end;

  if (FNotebook <> nil) and (FNotebookPageIndex >= 0)
     and (FNotebookPageIndex < FNotebook.PageCount) then
    FNotebook.Pages.Delete(FNotebookPageIndex);

  FPage := nil;
  FNotebook := nil;
end;

procedure TPlaylistTab.SetName(const AValue: string);
begin
  if FName = AValue then Exit;
  FName := AValue;
  if (FNotebook <> nil) and (FNotebookPageIndex >= 0) and
     (FNotebookPageIndex < FNotebook.PageCount) then
    FNotebook.Pages[FNotebookPageIndex] := AValue;
end;

procedure TPlaylistTab.TuneListTrackDblClick(Sender: TObject;
  const FileName: string; TrackIndex: Integer);
begin
  if Assigned(FOnTrackDblClick) then
    FOnTrackDblClick(Self, Self, FileName, TrackIndex);
end;

procedure TPlaylistTab.TuneListLoadAllComplete(Sender: TObject; Success: Boolean);
begin
  if Assigned(FOnLoadAllComplete) then
    FOnLoadAllComplete(Self);
end;

{ ------------------------------ TPlaylistTabs ----------------------------- }

constructor TPlaylistTabs.Create(AOwner: TComponent; ATabBar: TBGRATabBar;
  ANotebook: TNotebook);
begin
  inherited Create(AOwner);
  FTabBar := ATabBar;
  FNotebook := ANotebook;
  FTabs := TObjectList.Create(True);
  FPlayingTab := nil;
  FInReorder := False;

  FTabBar.OnTabAdd := @TabBarTabAdd;
  FTabBar.OnTabClose := @TabBarTabClose;
  FTabBar.OnTabChange := @TabBarTabChange;
  FTabBar.OnTabReorder := @TabBarTabReorder;
end;

destructor TPlaylistTabs.Destroy;
begin
  if FTabs <> nil then
    FreeAndNil(FTabs);
  inherited Destroy;
end;

function TPlaylistTabs.TabCount: Integer;
begin
  Result := FTabs.Count;
end;

function TPlaylistTabs.TabByIndex(AIndex: Integer): TPlaylistTab;
begin
  if (AIndex < 0) or (AIndex >= FTabs.Count) then
    Exit(nil);
  Result := TPlaylistTab(FTabs[AIndex]);
end;

function TPlaylistTabs.ActiveTab: TPlaylistTab;
begin
  Result := TabByIndex(FTabBar.ItemIndex);
end;

function TPlaylistTabs.TabByTuneList(AList: TZXTuneList): TPlaylistTab;
var
  I: Integer;
  T: TPlaylistTab;
begin
  Result := nil;
  if AList = nil then Exit;
  for I := 0 to FTabs.Count - 1 do
  begin
    T := TPlaylistTab(FTabs[I]);
    if T.TuneList = AList then
      Exit(T);
  end;
end;

function TPlaylistTabs.AddTab(const AName: string; AAskName: Boolean): TPlaylistTab;
var
  FinalName: string;
  S: string;
  Tab: TPlaylistTab;
begin
  Result := nil;
  FinalName := AName;

  if AAskName then
  begin
    if Assigned(FOnModalUpdate) then
      FOnModalUpdate(Self, True);
    try
      S := AName;
      if not InputQuery('Новый плейлист', 'Введите имя плейлиста:', S) then
        Exit; // отмена — ничего не создаём
      S := Trim(S);
      if S = '' then
        S := AName;
      FinalName := S;
    finally
      if Assigned(FOnModalUpdate) then
        FOnModalUpdate(Self, False);
    end;
  end;

  Tab := TPlaylistTab.Create(FNotebook, FinalName);
  Tab.OnTrackDblClick := @TabTrackDblClick;
  Tab.OnLoadAllComplete := @TabLoadAllComplete;
  FTabs.Add(Tab);

  FTabBar.AddTab(FinalName);

  { --- ВРЕМЕННАЯ ОТЛАДКА --- }
  if FTabBar.Owner is TForm then
    TForm(FTabBar.Owner).Caption := Format(
      'AFTER Add: TabCount=%d, NotebookPages=%d, PageIndex=%d, ListPtr=%p',
      [FTabBar.Tabs.Count, FNotebook.PageCount, FNotebook.PageIndex,
       Pointer(Tab.TuneList)]);
  { --- /ВРЕМЕННАЯ ОТЛАДКА --- }

  Result := Tab;

  if Assigned(FOnTabAdd) then
    FOnTabAdd(Self, Tab);
end;

procedure TPlaylistTabs.CloseTab(ATab: TPlaylistTab);
var
  Idx: Integer;
  AllowClose: Boolean;
begin
  if ATab = nil then Exit;
  Idx := FTabs.IndexOf(ATab);
  if Idx < 0 then Exit;

  AllowClose := True;
  if Assigned(FOnTabClose) then
    FOnTabClose(Self, ATab, AllowClose);
  if not AllowClose then Exit;

  if ATab = FPlayingTab then
  begin
    FPlayingTab := nil;
    UpdatePlayingIndex;
  end;

  ATab.DetachAndFree;
  FTabs.Delete(Idx);

  FTabBar.DeleteTab(Idx);

  UpdateNotebookIndexes;

  SyncNotebookToActive;
  UpdateActiveFlags;

  { --- ВРЕМЕННАЯ ОТЛАДКА --- }
  if FTabBar.Owner is TForm then
    TForm(FTabBar.Owner).Caption := Format(
      'AFTER Close: TabCount=%d, NotebookPages=%d, PageIndex=%d',
      [FTabBar.Tabs.Count, FNotebook.PageCount, FNotebook.PageIndex]);
  { --- /ВРЕМЕННАЯ ОТЛАДКА --- }
end;

procedure TPlaylistTabs.Clear;
begin
  while FTabs.Count > 0 do
    CloseTab(TPlaylistTab(FTabs[0]));
end;

procedure TPlaylistTabs.SetPlayingTab(ATab: TPlaylistTab);
begin
  if FPlayingTab = ATab then Exit;
  FPlayingTab := ATab;
  UpdateActiveFlags;
  UpdatePlayingIndex;
end;

procedure TPlaylistTabs.UpdateActiveFlags;
var
  I: Integer;
  T: TPlaylistTab;
begin
  for I := 0 to FTabs.Count - 1 do
  begin
    T := TPlaylistTab(FTabs[I]);
    if T.TuneList <> nil then
      T.TuneList.Active := (T = FPlayingTab);
  end;
end;

procedure TPlaylistTabs.UpdatePlayingIndex;
var
  Idx: Integer;
begin
  if FPlayingTab = nil then
  begin
    FTabBar.PlayingIndex := -1;
    Exit;
  end;
  Idx := FTabs.IndexOf(FPlayingTab);
  FTabBar.PlayingIndex := Idx;
end;

procedure TPlaylistTabs.SyncNotebookToActive;
begin
  if (FNotebook = nil) or (FTabBar = nil) then Exit;
  if (FTabBar.ItemIndex >= 0) and (FTabBar.ItemIndex < FNotebook.PageCount) then
    FNotebook.PageIndex := FTabBar.ItemIndex;
end;

procedure TPlaylistTabs.UpdateNotebookIndexes;
var
  I: Integer;
  T: TPlaylistTab;
begin
  for I := 0 to FTabs.Count - 1 do
  begin
    T := TPlaylistTab(FTabs[I]);
    if T.Page <> nil then
      T.NotebookPageIndex := T.Page.PageIndex;
  end;
end;

procedure TPlaylistTabs.TabBarTabAdd(Sender: TObject);
begin
  AddTab(Format('Playlist %d', [FTabs.Count + 1]), True);
end;

procedure TPlaylistTabs.TabBarTabClose(Sender: TObject; AIndex: Integer;
  var AllowClose: Boolean);
var
  Tab: TPlaylistTab;
begin
  Tab := TabByIndex(AIndex);
  if Tab = nil then
  begin
    AllowClose := False;
    Exit;
  end;

  CloseTab(Tab);
  AllowClose := False;
end;

procedure TPlaylistTabs.TabBarTabChange(Sender: TObject; AIndex: Integer);
var
  Tab: TPlaylistTab;
begin
  if FInReorder then Exit;
  if (AIndex >= 0) and (AIndex < FNotebook.PageCount) then
    FNotebook.PageIndex := AIndex;
  Tab := TabByIndex(AIndex);
  if Assigned(FOnActiveChanged) then
    FOnActiveChanged(Self, Tab);
end;

procedure TPlaylistTabs.TabBarTabReorder(Sender: TObject;
  AOldIndex, ANewIndex: Integer);
var
  I: Integer;
  T: TPlaylistTab;
begin
  if (AOldIndex < 0) or (AOldIndex >= FTabs.Count) then Exit;
  if (ANewIndex < 0) or (ANewIndex >= FTabs.Count) then Exit;
  if AOldIndex = ANewIndex then Exit;

  FInReorder := True;
  try
    FTabs.Move(AOldIndex, ANewIndex);

    for I := 0 to FTabs.Count - 1 do
    begin
      T := TPlaylistTab(FTabs[I]);
      if T.Page = nil then Continue;
      if T.Page.PageIndex <> I then
        FNotebook.Pages.Move(T.Page.PageIndex, I);
    end;

    UpdateNotebookIndexes;
    SyncNotebookToActive;
    UpdatePlayingIndex;
  finally
    FInReorder := False;
  end;
end;

procedure TPlaylistTabs.TabTrackDblClick(Sender: TObject;
  ATab: TPlaylistTab; const FileName: string; TrackIndex: Integer);
begin
  if Assigned(FOnTrackDblClick) then
    FOnTrackDblClick(Self, ATab, FileName, TrackIndex);
end;

procedure TPlaylistTabs.TabLoadAllComplete(Sender: TObject);
begin
  if Assigned(FOnLoadAllComplete) then
    FOnLoadAllComplete(Self);
end;

end.
