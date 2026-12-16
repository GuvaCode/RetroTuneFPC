unit ZXTuneList;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Graphics, Math,
  BGRABitmap, BGRABitmapTypes,
  BGRAVirtualScreen,
  PlayListIntf,
  LCLType, LCLIntf, LMessages, Forms,
  RetroTune.Spectrum,
  RetroTune.Decoder;

type
  TDrawStateItem = (dsSelected, dsFocused, dsHot);
  TDrawState = set of TDrawStateItem;

  TOnTrackDblClick = procedure(Sender: TObject; const FileName: string;
    TrackIndex: Integer) of object;
  TOnLoadStart = procedure(Sender: TObject; const FileName: string) of object;
  TOnLoadComplete = procedure(Sender: TObject; const FileName: string; Success: Boolean) of object;
  TOnLoadAllComplete = procedure(Sender: TObject; Success: Boolean) of object;
  TOnItemsReordered = procedure(Sender: TObject) of object;

  TTrackItem = record
    Title: string;
    Author: string;
    FormatName: string;
    Details: string;
    Path: string;
    TrackIndex: Integer;
    DurationMs: Int64;
  end;

  { TZXTuneList }

  TZXTuneList = class(TBGRAVirtualScreen)
  private
    FAuthorColor: TBGRAPixel;
    FDurationColor: TBGRAPixel;
    FFillPlay: Boolean;
    FItemHeight: Integer;
    FHeaderSize: Integer;
    FPlayingTitleColor: TBGRAPixel;
    FPlayLists: array of ICorePlayList;
    FItemIndex: Integer;
    FPlayingIndex: Integer;
    FTitleColor: TBGRAPixel;
    FTopIndex: Integer;

    FPlayingPath: string;
    FPlayingTrackIndex: Integer;
    FOnTrackDblClick: TOnTrackDblClick;
    FOnLoadStart: TOnLoadStart;
    FOnLoadComplete: TOnLoadComplete;
    FOnLoadAllComplete: TOnLoadAllComplete;
    FOnItemsReordered: TOnItemsReordered;

    FDragIndex: Integer;
    FDragStartY: Integer;
    FIsDragging: Boolean;

    { Скроллбар }
    FScrollWidth: Integer;
    FScrollDragging: Boolean;
    FScrollDragOffset: Integer;

    { Флаг отложенной перерисовки Bitmap }
    FNeedsRedraw: Boolean;

    { Цвета списка }
    FListBackground: TBGRAPixel;
    FRowColorEven: TBGRAPixel;
    FRowColorOdd: TBGRAPixel;
    FRowColorPlaying: TBGRAPixel;
    FRowColorSelected: TBGRAPixel;
    FRowSeparatorColor: TBGRAPixel;

    { Рамка }
    FBorderColor: TBGRAPixel;
    FBorderWidth: Integer;
    FDrawBorder: Boolean;

    { Цвета скроллбара }
    FScrollTrackColor: TBGRAPixel;
    FScrollThumbColor: TBGRAPixel;
    FScrollThumbActiveColor: TBGRAPixel;
    FScrollSeparatorColor: TBGRAPixel;

    { Чередование }
    FAlternateColors: Boolean;

    FLoadingThread: TThread;
    FLoadFileName: string;
    FIsLoading: Boolean;
    FItemsToAdd: array of TTrackItem;
    FLock: TRTLCriticalSection;

    FFilesToLoad: TStringList;
    FCurrentLoadIndex: Integer;
    FLoadSuccess: Boolean;
    FInternalLoadComplete: TOnLoadComplete;

    FPlayingBands: array[0..TuneSpectrumBands - 1] of Single;
    FShowPlayingViz: Boolean;
    FPlayingVizColor: TBGRAPixel;
    FPlayingVizFillColor: TBGRAPixel;

    { Активность: когда False — не подсвечиваем playing и не рисуем визуализацию }
    FActive: Boolean;

    { Счётчик BeginUpdate/EndUpdate — подавляет перерисовку при пакетных операциях }
    FUpdateCount: Integer;

    procedure SetFillPlay(AValue: Boolean);
    procedure SetShowPlayingViz(Value: Boolean);
    procedure SetPlayingVizColor(const Value: TBGRAPixel);
    procedure SetPlayingVizFillColor(const Value: TBGRAPixel);
    procedure DrawPlayingViz(const R: TRect);

    procedure SetAuthorColor(Value: TBGRAPixel);
    procedure SetDurationColor(Value: TBGRAPixel);
    procedure SetLibraryPath(const APath: string);
    procedure SetAlternateColors(Value: Boolean);

    procedure SetListBackground(const Value: TBGRAPixel);
    procedure SetPlayingTitleColor(Value: TBGRAPixel);
    procedure SetRowColorEven(const Value: TBGRAPixel);
    procedure SetRowColorOdd(const Value: TBGRAPixel);
    procedure SetRowColorPlaying(const Value: TBGRAPixel);
    procedure SetRowColorSelected(const Value: TBGRAPixel);
    procedure SetRowSeparatorColor(const Value: TBGRAPixel);

    procedure SetBorderColor(const Value: TBGRAPixel);
    procedure SetBorderWidth(Value: Integer);
    procedure SetDrawBorder(Value: Boolean);

    procedure SetScrollTrackColor(const Value: TBGRAPixel);
    procedure SetScrollThumbColor(const Value: TBGRAPixel);
    procedure SetScrollThumbActiveColor(const Value: TBGRAPixel);
    procedure SetScrollSeparatorColor(const Value: TBGRAPixel);

    procedure SetActive(Value: Boolean);

    procedure OnLoadThreadTerminate(Sender: TObject);
    procedure ProcessPendingItems;
    procedure DoLoadNextFile;
    procedure InternalOnFileLoaded(Sender: TObject; const FileName: string; Success: Boolean);

    function  GetCount: Integer;
    procedure SetCount(Value: Integer);

    function  NeedsScrollBar: Boolean;
    function  ScrollBarRect: TRect;
    function  ScrollThumbRect: TRect;
    function  PageSize: Integer;
    function  MaxTop: Integer;
    procedure ScrollToTop(NewTop: Integer);
    procedure ScrollBarMouseDown(X, Y: Integer);
    procedure ScrollBarMouseMove(X, Y: Integer);
    procedure ScrollBarMouseUp;

    procedure QueueRedraw;

    function  IsPlayingItem(Index: Integer): Boolean;
    procedure SetTitleColor(Value: TBGRAPixel);

    procedure DrawBorderInternal;

  protected
    procedure Paint; override;
    procedure RedrawBitmapContent; override;

    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    function  DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
      MousePos: TPoint): Boolean; override;
    procedure DblClick; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;

    procedure DrawItem(Index: Integer; const R: TRect; State: TDrawState);
    procedure DrawScrollBar;
    function  GetItemAtPos(Y: Integer): Integer;
    procedure SwapItems(Index1, Index2: Integer);
    procedure UpdatePlayingIndex;
    procedure InsureItemVisible;
    procedure InsurePlayingVisible;

  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure AddItem(const ATitle, AAuthor, AFormatName, ADetails,
      APath: string; ATrackIndex: Integer; ADurationMs: Int64 = 0);
    procedure AddItemFromInfo(const APath: string; const Info: TTuneInfo;
      ATrackIndex: Integer);
    procedure AddFile(const AFileName: string);
    procedure AddFileAsync(const AFileName: string);
    procedure AddFilesAsync(const FileNames: array of string);
    procedure ClearList;

    { Пакетное обновление: подавляет перерисовку до парного EndUpdate }
    procedure BeginUpdate;
    procedure EndUpdate;

    procedure SortByName;
    procedure SortByAuthor;
    procedure SortByFormat;
    procedure SortByDuration;

    procedure ApplySystemColors;
    procedure ApplyDarkTheme;
    procedure ApplyLightTheme;

    function GetPlayList(Index: Integer): ICorePlayList;
    function GetSelectedPlayList: ICorePlayList;
    function GetSelectedPath: string;
    function GetSelectedTrackIndex: Integer;
    function GetSelectedDurationMs: Int64;
    function GetPlayingPlayList: ICorePlayList;

    function GetLoadSucces: Boolean;

    procedure SetPlayingItem(const APath: string; ATrackIndex: Integer);
    { Устанавливает играющий трек по индексу строки в списке — так
      два одинаковых файла в разных позициях не путаются. }
    procedure SetPlayingItemByIndex(Index: Integer);
    procedure ClearPlayingItem;
    procedure Next;
    procedure Previous;

    procedure UpdatePlayingBands(const Bands: array of Single);

    property ShowPlayingViz: Boolean read FShowPlayingViz write SetShowPlayingViz;
    property FillPlay: Boolean read FFillPlay write SetFillPlay;
    property PlayingVizColor: TBGRAPixel read FPlayingVizColor write SetPlayingVizColor;
    property PlayingVizFillColor: TBGRAPixel read FPlayingVizFillColor write SetPlayingVizFillColor;

    property PlayLists[Index: Integer]: ICorePlayList read GetPlayList;
    property SelectedPlayList: ICorePlayList read GetSelectedPlayList;
    property SelectedPath: string read GetSelectedPath;
    property SelectedTrackIndex: Integer read GetSelectedTrackIndex;
    property SelectedDurationMs: Int64 read GetSelectedDurationMs;

    property Count: Integer read GetCount write SetCount;
    property ItemIndex: Integer read FItemIndex write FItemIndex;
    property TopIndex: Integer read FTopIndex write FTopIndex;
    property PlayingItemIndex: Integer read FPlayingIndex;
    property IsLoading: Boolean read FIsLoading;

    { Активна ли вкладка. Если False — playing-подсветка не рисуется,
      визуализация не отображается, FPlayingBands сбрасываются. }
    property Active: Boolean read FActive write SetActive default True;

    property ListBackground: TBGRAPixel read FListBackground write SetListBackground;
    property RowColorEven: TBGRAPixel read FRowColorEven write SetRowColorEven;
    property RowColorOdd: TBGRAPixel read FRowColorOdd write SetRowColorOdd;
    property RowColorPlaying: TBGRAPixel read FRowColorPlaying write SetRowColorPlaying;
    property RowColorSelected: TBGRAPixel read FRowColorSelected write SetRowColorSelected;
    property RowSeparatorColor: TBGRAPixel read FRowSeparatorColor write SetRowSeparatorColor;

    property BorderColor: TBGRAPixel read FBorderColor write SetBorderColor;
    property BorderWidth: Integer read FBorderWidth write SetBorderWidth;
    property DrawBorder: Boolean read FDrawBorder write SetDrawBorder;

    property ScrollTrackColor: TBGRAPixel read FScrollTrackColor write SetScrollTrackColor;
    property ScrollThumbColor: TBGRAPixel read FScrollThumbColor write SetScrollThumbColor;
    property ScrollThumbActiveColor: TBGRAPixel read FScrollThumbActiveColor write SetScrollThumbActiveColor;
    property ScrollSeparatorColor: TBGRAPixel read FScrollSeparatorColor write SetScrollSeparatorColor;

    property TitleColor: TBGRAPixel read FTitleColor write SetTitleColor;
    property AuthorColor: TBGRAPixel read FAuthorColor write SetAuthorColor;
    property DurationColor: TBGRAPixel read FDurationColor write SetDurationColor;
    property PlayingTitleColor: TBGRAPixel read FPlayingTitleColor write SetPlayingTitleColor;

  published
    property OnTrackDblClick: TOnTrackDblClick read FOnTrackDblClick write FOnTrackDblClick;
    property OnLoadStart: TOnLoadStart read FOnLoadStart write FOnLoadStart;
    property OnLoadComplete: TOnLoadComplete read FOnLoadComplete write FOnLoadComplete;
    property OnLoadAllComplete: TOnLoadAllComplete read FOnLoadAllComplete write FOnLoadAllComplete;
    property OnItemsReordered: TOnItemsReordered read FOnItemsReordered write FOnItemsReordered;

    property AlternateColors: Boolean read FAlternateColors write SetAlternateColors default True;
  end;

procedure Register;

implementation

uses
  Dialogs;

procedure Register;
begin
  RegisterComponents('Media', [TZXTuneList]);
end;

function FormatDuration(Ms: Int64): string;
var
  TotalSec, M, S: Integer;
begin
  if Ms <= 0 then Result := ''
  else
  begin
    TotalSec := Ms div 1000;
    M := TotalSec div 60;
    S := TotalSec mod 60;
    Result := Format('%d:%2.2d', [M, S]);
  end;
end;

function CompareByTitle(constref A, B: ICorePlayList): Integer;
begin
  Result := CompareText(A.Title, B.Title);
end;

function CompareByAuthor(constref A, B: ICorePlayList): Integer;
begin
  Result := CompareText(A.Author, B.Author);
  if Result = 0 then Result := CompareByTitle(A, B);
end;

function CompareByFormat(constref A, B: ICorePlayList): Integer;
begin
  Result := CompareText(A.FormatName, B.FormatName);
  if Result = 0 then Result := CompareByTitle(A, B);
end;

function CompareByDuration(constref A, B: ICorePlayList): Integer;
begin
  if A.DurationMs < B.DurationMs then Result := -1
  else if A.DurationMs > B.DurationMs then Result := 1
  else Result := CompareByTitle(A, B);
end;

type
  TPlayListCompareFunc = function(constref A, B: ICorePlayList): Integer;

procedure SortPlayListArray(var Arr: array of ICorePlayList; Compare: TPlayListCompareFunc);
var
  I, J: Integer;
  Tmp: ICorePlayList;
begin
  for I := 1 to High(Arr) do
  begin
    Tmp := Arr[I];
    J := I - 1;
    while (J >= 0) and (Compare(Arr[J], Tmp) > 0) do
    begin
      Arr[J + 1] := Arr[J];
      Dec(J);
    end;
    Arr[J + 1] := Tmp;
  end;
end;

{ --- Фоновый поток загрузки --- }

type
  TLoadThread = class(TThread)
  private
    FOwner: TZXTuneList;
    FFileName: string;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TZXTuneList; const AFileName: string);
  end;

constructor TLoadThread.Create(AOwner: TZXTuneList; const AFileName: string);
begin
  inherited Create(True);
  FreeOnTerminate := True;
  FOwner := AOwner;
  FFileName := AFileName;
end;

procedure TLoadThread.Execute;
var
  Decoder: ITuneDecoder;
  Info: TTuneInfo;
  I, TrackCount: Integer;
  PL: ICorePlayList;
  Item: TTrackItem;

  procedure PushItem(const AItem: TTrackItem);
  begin
    EnterCriticalSection(FOwner.FLock);
    try
      SetLength(FOwner.FItemsToAdd, Length(FOwner.FItemsToAdd) + 1);
      FOwner.FItemsToAdd[High(FOwner.FItemsToAdd)] := AItem;
    finally
      LeaveCriticalSection(FOwner.FLock);
    end;
  end;

begin
  if Terminated then Exit;

  try
    try
    {  Decoder := TTuneDecoders.OpenData(
        TTuneDecoders.ReadData(FFileName),
        ExtractFileExt(FFileName));  }
        Decoder := TTuneDecoders.Open(FFileName);

    except
      on E: Exception do Exit;
    end;
    if Decoder = nil then Exit;

    Info := Decoder.GetInfo;
    TrackCount := Info.TrackCount;
    if TrackCount < 1 then
      TrackCount := 1;

    for I := 0 to TrackCount - 1 do
    begin
      if Terminated then Break;

      PL := NewCorePlayListFromInfo(FFileName, Info, I);

      Item.Title      := PL.Title;
      Item.Author     := PL.Author;
      Item.FormatName := PL.FormatName;
      Item.Details    := PL.Details;
      Item.Path       := PL.Path;
      Item.TrackIndex := PL.TrackIndex;
      Item.DurationMs := PL.DurationMs;

      PushItem(Item);
    end;
  except
    on E: Exception do ;
  end;
end;

{ TZXTuneList }

constructor TZXTuneList.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FItemHeight := 52;
  FHeaderSize := 0;
  FItemIndex := -1;
  FPlayingIndex := -1;
  FTopIndex := 0;
  FPlayingPath := '';
  FPlayingTrackIndex := -1;
  FIsLoading := False;
  FLoadSuccess := True;
  FInternalLoadComplete := nil;
  FDragIndex := -1;
  FDragStartY := 0;
  FIsDragging := False;
  FFilesToLoad := TStringList.Create;
  FCurrentLoadIndex := 0;
  FFillPlay := False;
  FScrollWidth := 12;
  FScrollDragging := False;
  FScrollDragOffset := 0;

  FNeedsRedraw := True;

  FAlternateColors := True;
  FActive := True;

  FUpdateCount := 0;

  FListBackground     := BGRA(14, 23, 42, 255);
  FRowColorEven       := BGRA(20, 32, 55, 255);
  FRowColorOdd        := BGRA(26, 40, 68, 255);
  FRowColorPlaying    := BGRA(22, 131, 216, 220);
  FRowColorSelected   := BGRA(40, 60, 90, 200);
  FRowSeparatorColor  := BGRA(30, 30, 30, 255);

  FBorderColor := ColorToBGRA(ColorToRGB(clScrollBar));
  FBorderWidth := 1;
  FDrawBorder := True;

  FScrollTrackColor       := BGRA(10, 18, 32, 255);
  FScrollThumbColor       := BGRA(40, 60, 90, 255);
  FScrollThumbActiveColor := BGRA(66, 165, 245, 255);
  FScrollSeparatorColor   := BGRA(40, 60, 90, 128);

  FTitleColor         := BGRA(235, 235, 235, 255);
  FAuthorColor        := BGRA(170, 170, 170, 255);
  FDurationColor      := BGRA(170, 170, 170, 255);
  FPlayingTitleColor  := BGRA(255, 255, 255, 255);

  FShowPlayingViz := True;
  FPlayingVizColor := BGRA(66, 165, 245, 255);
  FPlayingVizFillColor := BGRA(66, 165, 245, 60);
  FillChar(FPlayingBands, SizeOf(FPlayingBands), 0);

  InitCriticalSection(FLock);

  Width := 300;
  Height := 200;
  TabStop := True;
  Color := clBlack;
  BitmapAutoScale := False;
end;

destructor TZXTuneList.Destroy;
begin
  if FLoadingThread <> nil then
  begin
    FLoadingThread.Terminate;
    FLoadingThread.WaitFor;
    FLoadingThread := nil;
  end;
  FFilesToLoad.Free;
  DoneCriticalSection(FLock);
  SetLength(FItemsToAdd, 0);
  SetLength(FPlayLists, 0);
  inherited Destroy;
end;

procedure TZXTuneList.BeginUpdate;
begin
  Inc(FUpdateCount);
end;

procedure TZXTuneList.EndUpdate;
begin
  if FUpdateCount > 0 then
    Dec(FUpdateCount);
  if FUpdateCount = 0 then
    QueueRedraw;
end;

procedure TZXTuneList.QueueRedraw;
begin
  FNeedsRedraw := True;
  if FUpdateCount = 0 then
    Invalidate;
end;

{ --- Сеттеры цветов --- }

procedure TZXTuneList.SetAlternateColors(Value: Boolean);
begin
  if FAlternateColors <> Value then
  begin
    FAlternateColors := Value;
    QueueRedraw;
  end;
end;

procedure TZXTuneList.SetListBackground(const Value: TBGRAPixel);
begin
  FListBackground := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetPlayingTitleColor(Value: TBGRAPixel);
begin
  FPlayingTitleColor := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetRowColorEven(const Value: TBGRAPixel);
begin
  FRowColorEven := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetRowColorOdd(const Value: TBGRAPixel);
begin
  FRowColorOdd := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetRowColorPlaying(const Value: TBGRAPixel);
begin
  FRowColorPlaying := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetRowColorSelected(const Value: TBGRAPixel);
begin
  FRowColorSelected := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetRowSeparatorColor(const Value: TBGRAPixel);
begin
  FRowSeparatorColor := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetBorderColor(const Value: TBGRAPixel);
begin
  if FBorderColor <> Value then
  begin
    FBorderColor := Value;
    QueueRedraw;
  end;
end;

procedure TZXTuneList.SetBorderWidth(Value: Integer);
begin
  if Value < 0 then Value := 0;
  if FBorderWidth <> Value then
  begin
    FBorderWidth := Value;
    QueueRedraw;
  end;
end;

procedure TZXTuneList.SetDrawBorder(Value: Boolean);
begin
  if FDrawBorder <> Value then
  begin
    FDrawBorder := Value;
    QueueRedraw;
  end;
end;

procedure TZXTuneList.SetScrollTrackColor(const Value: TBGRAPixel);
begin
  FScrollTrackColor := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetScrollThumbColor(const Value: TBGRAPixel);
begin
  FScrollThumbColor := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetScrollThumbActiveColor(const Value: TBGRAPixel);
begin
  FScrollThumbActiveColor := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetScrollSeparatorColor(const Value: TBGRAPixel);
begin
  FScrollSeparatorColor := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetActive(Value: Boolean);
begin
  if FActive <> Value then
  begin
    FActive := Value;
    if not FActive then
      FillChar(FPlayingBands, SizeOf(FPlayingBands), 0);
    QueueRedraw;
  end;
end;

{ --- Базовые --- }

function TZXTuneList.GetCount: Integer;
begin
  Result := Length(FPlayLists);
end;

procedure TZXTuneList.SetCount(Value: Integer);
var
  SavedTop: Integer;
begin
  SavedTop := FTopIndex;
  SetLength(FPlayLists, Value);
  FTopIndex := SavedTop;
  InsureItemVisible;
  if FUpdateCount = 0 then
    QueueRedraw;
end;

procedure TZXTuneList.SetLibraryPath(const APath: string);
begin
  // FLibraryPath := APath;
end;

procedure TZXTuneList.SetAuthorColor(Value: TBGRAPixel);
begin
  FAuthorColor := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetDurationColor(Value: TBGRAPixel);
begin
  FDurationColor := Value;
  QueueRedraw;
end;

{ --- Скроллбар --- }

function TZXTuneList.PageSize: Integer;
begin
  Result := ClientHeight div FItemHeight;
  if Result < 1 then Result := 1;
end;

function TZXTuneList.MaxTop: Integer;
begin
  Result := Count - PageSize;
  if Result < 0 then Result := 0;
end;

function TZXTuneList.NeedsScrollBar: Boolean;
begin
  Result := Count > PageSize;
end;

function TZXTuneList.ScrollBarRect: TRect;
begin
  Result := Rect(ClientWidth - FScrollWidth, 0, ClientWidth, ClientHeight);
end;

function TZXTuneList.ScrollThumbRect: TRect;
var
  ScrollRect: TRect;
  TrackH, ThumbH, ThumbTop: Integer;
  MaxTopV: Integer;
begin
  ScrollRect := ScrollBarRect;
  TrackH := ScrollRect.Height;
  MaxTopV := MaxTop;
  if (MaxTopV <= 0) or (Count <= 0) then
  begin
    Result := Rect(ScrollRect.Left, 0, ScrollRect.Right, TrackH);
    Exit;
  end;
  ThumbH := Max(24, (TrackH * PageSize) div Count);
  if FTopIndex >= MaxTopV then
    ThumbTop := TrackH - ThumbH
  else
    ThumbTop := (TrackH - ThumbH) * FTopIndex div MaxTopV;
  Result := Rect(ScrollRect.Left + 1, ThumbTop, ScrollRect.Right - 1, ThumbTop + ThumbH);
end;

procedure TZXTuneList.ScrollToTop(NewTop: Integer);
begin
  if NewTop < 0 then NewTop := 0;
  if NewTop > MaxTop then NewTop := MaxTop;
  if NewTop <> FTopIndex then
  begin
    FTopIndex := NewTop;
    QueueRedraw;
  end;
end;

procedure TZXTuneList.ScrollBarMouseDown(X, Y: Integer);
var
  ThumbR: TRect;
begin
  if not NeedsScrollBar then Exit;
  ThumbR := ScrollThumbRect;
  if (Y >= ThumbR.Top) and (Y < ThumbR.Bottom) then
  begin
    FScrollDragging := True;
    FScrollDragOffset := Y - ThumbR.Top;
  end
  else
  begin
    if Y < ThumbR.Top then
      ScrollToTop(FTopIndex - PageSize)
    else
      ScrollToTop(FTopIndex + PageSize);
  end;
end;

procedure TZXTuneList.ScrollBarMouseMove(X, Y: Integer);
var
  ScrollRect: TRect;
  TrackH, ThumbH, ThumbTop, NewTop: Integer;
  MaxTopV: Integer;
begin
  if not FScrollDragging then Exit;
  if not NeedsScrollBar then Exit;

  ScrollRect := ScrollBarRect;
  TrackH := ScrollRect.Height;
  MaxTopV := MaxTop;
  if MaxTopV <= 0 then Exit;

  ThumbH := Max(24, (TrackH * PageSize) div Count);
  ThumbTop := Y - FScrollDragOffset;
  if ThumbTop < 0 then ThumbTop := 0;
  if ThumbTop > TrackH - ThumbH then ThumbTop := TrackH - ThumbH;

  if TrackH - ThumbH <= 0 then
    NewTop := 0
  else
    NewTop := MaxTopV * ThumbTop div (TrackH - ThumbH);

  if NewTop <> FTopIndex then
  begin
    FTopIndex := NewTop;
    QueueRedraw;
  end;
end;

procedure TZXTuneList.ScrollBarMouseUp;
begin
  FScrollDragging := False;
end;

procedure TZXTuneList.InsureItemVisible;
var
  PageS: Integer;
begin
  if FItemIndex < 0 then Exit;

  PageS := PageSize;
  if FItemIndex < FTopIndex then
    FTopIndex := FItemIndex
  else if FItemIndex >= FTopIndex + PageS then
    FTopIndex := FItemIndex - PageS + 1;
  if FTopIndex < 0 then FTopIndex := 0;
  if FTopIndex > MaxTop then FTopIndex := MaxTop;
end;

procedure TZXTuneList.InsurePlayingVisible;
var
  PageS: Integer;
begin
  if FPlayingIndex < 0 then Exit;

  PageS := PageSize;
  if FPlayingIndex < FTopIndex then
    FTopIndex := FPlayingIndex
  else if FPlayingIndex >= FTopIndex + PageS then
    FTopIndex := FPlayingIndex - PageS + 1;
  if FTopIndex < 0 then FTopIndex := 0;
  if FTopIndex > MaxTop then FTopIndex := MaxTop;
end;

procedure TZXTuneList.DblClick;
var
  Idx: Integer;
  PL: ICorePlayList;
begin
  inherited DblClick;
  Idx := FItemIndex;
  if (Idx >= 0) and (Idx < Length(FPlayLists)) then
  begin
    PL := FPlayLists[Idx];
    SetPlayingItemByIndex(Idx);
    if Assigned(FOnTrackDblClick) then
      FOnTrackDblClick(Self, PL.Path, PL.TrackIndex);
  end;
end;

{ --- Отрисовка --- }

procedure TZXTuneList.DrawBorderInternal;
var
  W, H, B: Integer;
begin
  if not FDrawBorder or (FBorderWidth <= 0) then Exit;
  if Bitmap = nil then Exit;

  W := Bitmap.Width;
  H := Bitmap.Height;
  B := FBorderWidth;

  Bitmap.FillRect(0, H - B, W, H, FBorderColor, dmSet);
  Bitmap.FillRect(0, 0, B, H - B, FBorderColor, dmSet);
  Bitmap.FillRect(W - B, 0, W, H - B, FBorderColor, dmSet);
end;

procedure TZXTuneList.Paint;
begin
  if FNeedsRedraw then
  begin
    RedrawBitmapContent;
    FNeedsRedraw := False;
  end;
  inherited Paint;
end;

procedure TZXTuneList.RedrawBitmapContent;
var
  I, Y, RightEdge: Integer;
  R: TRect;
  State: TDrawState;
  B: Integer;
begin
  if Bitmap = nil then Exit;

  Bitmap.FillRect(0, 0, Bitmap.Width, Bitmap.Height, FListBackground, dmSet);

  Bitmap.FontName := 'default';
  Bitmap.FontHeight := -14;
  Bitmap.FontStyle := [];

  B := 0;
  if FDrawBorder then
    B := FBorderWidth;

  if Length(FPlayLists) = 0 then
  begin
    Bitmap.TextRect(Rect(B, B, Bitmap.Width - B, Bitmap.Height - B),
      'Список пуст', taCenter, tlCenter, BGRA(128, 128, 128, 255));
    DrawBorderInternal;
    DrawScrollBar;
    Exit;
  end;

  if NeedsScrollBar then
    RightEdge := ClientWidth - FScrollWidth
  else
    RightEdge := ClientWidth;

  Y := -FTopIndex * FItemHeight + B;
  Dec(RightEdge, B);

  for I := 0 to High(FPlayLists) do
  begin
    if (Y + FItemHeight > 0) and (Y < Bitmap.Height) then
    begin
      R := Rect(B, Y, RightEdge, Y + FItemHeight);
      State := [];
      if I = FItemIndex then
        State := State + [dsSelected];
      DrawItem(I, R, State);
    end;
    if Y > Bitmap.Height then Break;
    Inc(Y, FItemHeight);
  end;

  DrawBorderInternal;
  DrawScrollBar;
end;

procedure TZXTuneList.DrawScrollBar;
var
  ScrollR, ThumbR: TRect;
begin
  if not NeedsScrollBar then Exit;

  ScrollR := ScrollBarRect;
  ThumbR := ScrollThumbRect;

  Bitmap.FillRect(ScrollR.Left, ScrollR.Top, ScrollR.Right, ScrollR.Bottom,
    FScrollTrackColor, dmSet);

  Bitmap.DrawLineAntialias(ScrollR.Left, ScrollR.Top, ScrollR.Left, ScrollR.Bottom,
    FScrollSeparatorColor, 1);

  if FScrollDragging then
    Bitmap.FillRect(ThumbR.Left, ThumbR.Top, ThumbR.Right, ThumbR.Bottom,
      FScrollThumbActiveColor, dmSet)
  else
    Bitmap.FillRect(ThumbR.Left, ThumbR.Top, ThumbR.Right, ThumbR.Bottom,
      FScrollThumbColor, dmSet);
end;

procedure TZXTuneList.DrawItem(Index: Integer; const R: TRect; State: TDrawState);
var
  SelR, TimeR, TextR: TRect;
  IsPlaying, IsSelected: Boolean;
  AuthorLine, DurStr, TitleStr: string;
  FontH, TextW: Integer;
  RowBg: TBGRAPixel;
begin
  if (Index < 0) or (Index >= Length(FPlayLists)) then Exit;

  SelR := R;

  if FAlternateColors then
  begin
    if (Index mod 2) = 0 then
      RowBg := FRowColorEven
    else
      RowBg := FRowColorOdd;
  end
  else
    RowBg := FRowColorEven;

  Bitmap.FillRect(SelR.Left, SelR.Top, SelR.Right, SelR.Bottom, RowBg, dmSet);

  Bitmap.DrawLineAntialias(SelR.Left, SelR.Bottom - 1, SelR.Right, SelR.Bottom - 1,
    FRowSeparatorColor, 1);

  IsPlaying  := IsPlayingItem(Index);
  IsSelected := (FItemIndex = Index) or (dsSelected in State);

  if IsPlaying and FFillPlay then
    Bitmap.FillRect(SelR.Left, SelR.Top, SelR.Right, SelR.Bottom,
      FRowColorPlaying, dmSet)
  else if IsSelected then
    Bitmap.FillRect(SelR.Left, SelR.Top, SelR.Right, SelR.Bottom,
      FRowColorSelected, dmSet);

  if FIsDragging and (FDragIndex = Index) then
    Bitmap.FillRect(SelR.Left, SelR.Top, SelR.Right, SelR.Bottom,
      BGRA(80, 80, 0, 200), dmSet);

  if IsPlaying and FShowPlayingViz then
    DrawPlayingViz(R);

  DurStr := FormatDuration(FPlayLists[Index].DurationMs);

  TimeR.Right := R.Right - 8;
  TimeR.Left := TimeR.Right - 70;

  TextR := R;
  TextR.Left := 12;
  TextR.Right := TimeR.Left - 8;

  Bitmap.FontName := 'default';

  TitleStr := FPlayLists[Index].Title;
  if TitleStr = '' then TitleStr := ExtractFileName(FPlayLists[Index].Path);

  Bitmap.FontHeight := -16;
  if IsPlaying then
    Bitmap.FontStyle := [fsBold]
  else
    Bitmap.FontStyle := [];

  FontH := Abs(Bitmap.FontHeight);

  TextR.Top := R.Top + (R.Height - (FontH * 2 + 4)) div 2;

  if IsPlaying then
    Bitmap.TextOut(TextR.Left, TextR.Top, TitleStr, FPlayingTitleColor)
  else
    Bitmap.TextOut(TextR.Left, TextR.Top, TitleStr, FTitleColor);

  AuthorLine := '';
  if FPlayLists[Index].Author <> '' then
    AuthorLine := FPlayLists[Index].Author;
  if FPlayLists[Index].Details <> '' then
  begin
    if AuthorLine <> '' then AuthorLine := AuthorLine + '   ';
    AuthorLine := AuthorLine + FPlayLists[Index].Details;
  end;
  if FPlayLists[Index].FormatName <> '' then
  begin
    if AuthorLine <> '' then AuthorLine := AuthorLine + '   ';
    AuthorLine := AuthorLine + '[' + FPlayLists[Index].FormatName + ']';
  end;

  Bitmap.FontHeight := -13;
  Bitmap.FontStyle := [];
  Bitmap.TextOut(TextR.Left, TextR.Top + FontH + 4, AuthorLine, FAuthorColor);

  if DurStr <> '' then
  begin
    Bitmap.FontHeight := -13;
    Bitmap.FontStyle := [];
    TextW := Bitmap.TextSize(DurStr).cx;
    TimeR.Top := R.Top + (R.Height - Abs(Bitmap.FontHeight)) div 2;
    Bitmap.TextOut(TimeR.Right - TextW, TimeR.Top, DurStr, FDurationColor);
  end;
end;

{ --- Мышь --- }

function TZXTuneList.GetItemAtPos(Y: Integer): Integer;
var
  EffectiveY: Integer;
begin
  if Length(FPlayLists) = 0 then Exit(-1);
  EffectiveY := Y - FBorderWidth;
  if EffectiveY < 0 then EffectiveY := 0;
  Result := (EffectiveY + FTopIndex * FItemHeight) div FItemHeight;
  if Result < 0 then Result := 0;
  if Result >= Length(FPlayLists) then Result := Length(FPlayLists) - 1;
end;

procedure TZXTuneList.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);

  if CanFocus and not Focused then
    SetFocus;

  if Button = mbLeft then
  begin
    if NeedsScrollBar and (X >= ClientWidth - FScrollWidth) then
    begin
      ScrollBarMouseDown(X, Y);
      QueueRedraw;
      Exit;
    end;

    if Length(FPlayLists) = 0 then Exit;

    FItemIndex := GetItemAtPos(Y);
    FDragIndex := FItemIndex;
    FDragStartY := Y;
    FIsDragging := False;
    QueueRedraw;
  end;
end;

procedure TZXTuneList.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  NewIndex: Integer;
begin
  inherited MouseMove(Shift, X, Y);

  if FScrollDragging then
  begin
    ScrollBarMouseMove(X, Y);
    Exit;
  end;

  if (ssLeft in Shift) and (FDragIndex >= 0) and not FIsLoading then
  begin
    if not FIsDragging and (Abs(Y - FDragStartY) > 5) then
    begin
      FIsDragging := True;
      Screen.Cursor := crDrag;
      QueueRedraw;
      Exit;
    end;
    if FIsDragging then
    begin
      NewIndex := GetItemAtPos(Y);
      if (NewIndex >= 0) and (NewIndex <> FDragIndex) and (NewIndex < Length(FPlayLists)) then
      begin
        SwapItems(FDragIndex, NewIndex);
        FDragIndex := NewIndex;
        QueueRedraw;
        if Assigned(FOnItemsReordered) then FOnItemsReordered(Self);
      end;
    end;
  end;
end;

procedure TZXTuneList.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);

  if FScrollDragging then
  begin
    ScrollBarMouseUp;
    QueueRedraw;
  end;

  if (Button = mbLeft) and FIsDragging then
  begin
    FIsDragging := False;
    FDragIndex := -1;
    Screen.Cursor := crDefault;
    QueueRedraw;
  end;
end;

function TZXTuneList.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
  MousePos: TPoint): Boolean;
var
  Delta, NewIndex: Integer;
begin
  if Count = 0 then begin Result := False; Exit; end;

  Delta := 0;
  if WheelDelta > 0 then Delta := -1
  else if WheelDelta < 0 then Delta := 1
  else begin Result := False; Exit; end;

  if FItemIndex < 0 then
    NewIndex := FTopIndex + Delta
  else
    NewIndex := FItemIndex + Delta;

  if NewIndex < 0 then NewIndex := 0;
  if NewIndex >= Count then NewIndex := Count - 1;

  if NewIndex <> FItemIndex then
  begin
    FItemIndex := NewIndex;
    InsureItemVisible;
    QueueRedraw;
  end;
  Result := True;
end;

procedure TZXTuneList.KeyDown(var Key: Word; Shift: TShiftState);
var
  NewIndex: Integer;
begin
  inherited KeyDown(Key, Shift);
  if Count = 0 then Exit;
  case Key of
    VK_DOWN:
      begin
        NewIndex := FItemIndex + 1;
        if NewIndex >= Count then NewIndex := Count - 1;
        FItemIndex := NewIndex;
        InsureItemVisible;
        QueueRedraw;
        Key := 0;
      end;
    VK_UP:
      begin
        NewIndex := FItemIndex - 1;
        if NewIndex < 0 then NewIndex := 0;
        FItemIndex := NewIndex;
        InsureItemVisible;
        QueueRedraw;
        Key := 0;
      end;
    VK_NEXT:
      begin
        NewIndex := FItemIndex + PageSize;
        if NewIndex >= Count then NewIndex := Count - 1;
        FItemIndex := NewIndex;
        InsureItemVisible;
        QueueRedraw;
        Key := 0;
      end;
    VK_PRIOR:
      begin
        NewIndex := FItemIndex - PageSize;
        if NewIndex < 0 then NewIndex := 0;
        FItemIndex := NewIndex;
        InsureItemVisible;
        QueueRedraw;
        Key := 0;
      end;
    VK_HOME:
      begin
        FItemIndex := 0;
        FTopIndex := 0;
        QueueRedraw;
        Key := 0;
      end;
    VK_END:
      begin
        FItemIndex := Count - 1;
        InsureItemVisible;
        QueueRedraw;
        Key := 0;
      end;
    VK_RETURN:
      begin
        if (FItemIndex >= 0) and (FItemIndex < Count) then
        begin
          SetPlayingItemByIndex(FItemIndex);
          if Assigned(FOnTrackDblClick) then
            FOnTrackDblClick(Self, FPlayLists[FItemIndex].Path,
              FPlayLists[FItemIndex].TrackIndex);
        end;
        Key := 0;
      end;
  end;
end;

procedure TZXTuneList.SwapItems(Index1, Index2: Integer);
var
  Temp: ICorePlayList;
begin
  if (Index1 < 0) or (Index2 < 0) or
     (Index1 >= Length(FPlayLists)) or (Index2 >= Length(FPlayLists)) or
     (Index1 = Index2) then Exit;
  Temp := FPlayLists[Index1];
  FPlayLists[Index1] := FPlayLists[Index2];
  FPlayLists[Index2] := Temp;
  if FItemIndex = Index1 then FItemIndex := Index2
  else if FItemIndex = Index2 then FItemIndex := Index1;
  if FPlayingIndex = Index1 then FPlayingIndex := Index2
  else if FPlayingIndex = Index2 then FPlayingIndex := Index1;
end;

procedure TZXTuneList.UpdatePlayingIndex;
var
  I: Integer;
begin
  if FPlayingPath = '' then Exit;
  for I := 0 to High(FPlayLists) do
  begin
    if (FPlayLists[I].Path = FPlayingPath) and
       (FPlayLists[I].TrackIndex = FPlayingTrackIndex) then
    begin
      FPlayingIndex := I;
      Exit;
    end;
  end;
  FPlayingIndex := -1;
end;

{ --- Публичные методы --- }

procedure TZXTuneList.AddItem(const ATitle, AAuthor, AFormatName, ADetails,
  APath: string; ATrackIndex: Integer; ADurationMs: Int64);
var
  L, SavedTop: Integer;
begin
  SavedTop := FTopIndex;
  L := Length(FPlayLists);
  SetLength(FPlayLists, L + 1);
  FPlayLists[L] := NewCorePlayList(ATitle, AAuthor, AFormatName, ADetails,
    APath, ATrackIndex, ADurationMs);
  FTopIndex := SavedTop;
  if FUpdateCount = 0 then
    QueueRedraw;
end;

procedure TZXTuneList.AddItemFromInfo(const APath: string;
  const Info: TTuneInfo; ATrackIndex: Integer);
var
  L, SavedTop: Integer;
begin
  SavedTop := FTopIndex;
  L := Length(FPlayLists);
  SetLength(FPlayLists, L + 1);
  FPlayLists[L] := NewCorePlayListFromInfo(APath, Info, ATrackIndex);
  FTopIndex := SavedTop;
  if FUpdateCount = 0 then
    QueueRedraw;
end;

procedure TZXTuneList.AddFile(const AFileName: string);
var
  Decoder: ITuneDecoder;
  Info: TTuneInfo;
  I, TrackCount: Integer;
  Ext: string;
begin
  try
    Ext := ExtractFileExt(AFileName);
    Decoder := TTuneDecoders.Open(AFileName);

    //Decoder := TTuneDecoders.OpenData(TTuneDecoders.ReadData(AFileName), Ext);
  except
    on E: Exception do
    begin
      WriteLn('Decoder open error: ', E.Message);
      Exit;
    end;
  end;
  if Decoder = nil then Exit;

  Info := Decoder.GetInfo;
  TrackCount := Info.TrackCount;
  if TrackCount < 1 then
    TrackCount := 1;

  BeginUpdate;
  try
    for I := 0 to TrackCount - 1 do
      AddItemFromInfo(AFileName, Info, I);
  finally
    EndUpdate;
  end;
end;

procedure TZXTuneList.AddFileAsync(const AFileName: string);
begin
  if FIsLoading then Exit;
  FIsLoading := True;
  FLoadFileName := AFileName;
  SetLength(FItemsToAdd, 0);
  if Assigned(FOnLoadStart) then FOnLoadStart(Self, AFileName);
  QueueRedraw;
  FLoadingThread := TLoadThread.Create(Self, AFileName);
  TLoadThread(FLoadingThread).OnTerminate := @OnLoadThreadTerminate;
  FLoadingThread.Start;
end;

procedure TZXTuneList.AddFilesAsync(const FileNames: array of string);
var
  I: Integer;
begin
  if FIsLoading then Exit;
  if Length(FileNames) = 0 then Exit;
  FInternalLoadComplete := FOnLoadComplete;
  FFilesToLoad.Clear;
  for I := 0 to High(FileNames) do FFilesToLoad.Add(FileNames[I]);
  FCurrentLoadIndex := 0;
  FLoadSuccess := True;
  FOnLoadComplete := @InternalOnFileLoaded;
  DoLoadNextFile;
end;

procedure TZXTuneList.DoLoadNextFile;
begin
  if FCurrentLoadIndex >= FFilesToLoad.Count then
  begin
    FIsLoading := False;
    FOnLoadComplete := FInternalLoadComplete;
    FInternalLoadComplete := nil;
    QueueRedraw;
    if Assigned(FOnLoadAllComplete) then FOnLoadAllComplete(Self, FLoadSuccess);
    Exit;
  end;
  AddFileAsync(FFilesToLoad[FCurrentLoadIndex]);
end;

procedure TZXTuneList.InternalOnFileLoaded(Sender: TObject; const FileName: string; Success: Boolean);
begin
  if not Success then FLoadSuccess := False;
  Inc(FCurrentLoadIndex);
  DoLoadNextFile;
end;

procedure TZXTuneList.ProcessPendingItems;
var
  I, SavedTop: Integer;
begin
  if Length(FItemsToAdd) = 0 then Exit;
  SavedTop := FTopIndex;
  EnterCriticalSection(FLock);
  try
    BeginUpdate;
    try
      for I := 0 to High(FItemsToAdd) do
      begin
        with FItemsToAdd[I] do
          AddItem(Title, Author, FormatName, Details, Path, TrackIndex, DurationMs);
      end;
      SetLength(FItemsToAdd, 0);
    finally
      EndUpdate;
    end;
  finally
    LeaveCriticalSection(FLock);
  end;
  FTopIndex := SavedTop;
  QueueRedraw;
end;

procedure TZXTuneList.OnLoadThreadTerminate(Sender: TObject);
var
  Success: Boolean;
  SavedTop: Integer;
begin
  SavedTop := FTopIndex;
  Success := Length(FItemsToAdd) > 0;
  ProcessPendingItems;
  FIsLoading := False;
  FLoadingThread := nil;
  FTopIndex := SavedTop;
  QueueRedraw;
  if Assigned(FOnLoadComplete) then FOnLoadComplete(Self, FLoadFileName, Success);
end;

procedure TZXTuneList.SortByName;
begin
  SortPlayListArray(FPlayLists, @CompareByTitle);
  UpdatePlayingIndex;
  InsurePlayingVisible;
  QueueRedraw;
end;

procedure TZXTuneList.SortByAuthor;
begin
  SortPlayListArray(FPlayLists, @CompareByAuthor);
  UpdatePlayingIndex;
  InsurePlayingVisible;
  QueueRedraw;
end;

procedure TZXTuneList.SortByFormat;
begin
  SortPlayListArray(FPlayLists, @CompareByFormat);
  UpdatePlayingIndex;
  InsurePlayingVisible;
  QueueRedraw;
end;

procedure TZXTuneList.SortByDuration;
begin
  SortPlayListArray(FPlayLists, @CompareByDuration);
  UpdatePlayingIndex;
  InsurePlayingVisible;
  QueueRedraw;
end;

procedure TZXTuneList.ApplySystemColors;
var
  HighlightBGRA: TBGRAPixel;
  WT: TBGRAPixel;
begin
  Color            := clWindow;
  ListBackground   := ColorToBGRA(ColorToRGB(clWindow));
  AlternateColors  := True;
  RowColorEven     := ColorToBGRA(ColorToRGB(clWindow));

  RowColorOdd      := BGRA(
    (RowColorEven.red   * 95) div 100,
    (RowColorEven.green * 95) div 100,
    (RowColorEven.blue  * 95) div 100,
    255
  );
  RowSeparatorColor := RowColorEven;

  HighlightBGRA := ColorToBGRA(ColorToRGB(clHighlight));

  RowColorSelected := BGRA(
    Min(255, (HighlightBGRA.red   + 255) div 2),
    Min(255, (HighlightBGRA.green + 255) div 2),
    Min(255, (HighlightBGRA.blue  + 255) div 2),
    255
  );
  RowColorPlaying := HighlightBGRA;

  WT := ColorToBGRA(ColorToRGB(clWindowText));

  TitleColor := WT;

  AuthorColor := BGRA(
    Min(255, (ListBackground.red   + 255) div 8),
    Min(255, (ListBackground.green + 255) div 8),
    Min(255, (ListBackground.blue  + 255) div 8),
    255
  );

  DurationColor := AuthorColor;

  PlayingTitleColor := clWindowText;

  BorderColor := ColorToBGRA(ColorToRGB(clScrollBar));
  BorderWidth := 1;
  DrawBorder := True;

  ScrollTrackColor       := ColorToBGRA(ColorToRGB(clBtnFace));
  ScrollThumbColor       := ColorToBGRA(ColorToRGB(clScrollBar));
  ScrollThumbActiveColor := HighlightBGRA;
  ScrollSeparatorColor   := ColorToBGRA(ColorToRGB(clBtnShadow));
end;

procedure TZXTuneList.ApplyDarkTheme;
var
  WT: TBGRAPixel;
begin
  Color          := clBlack;
  ListBackground := BGRA(14, 23, 42, 255);
  AlternateColors := True;

  RowColorEven := BGRA(20, 32, 55, 255);
  RowColorOdd  := BGRA(26, 40, 68, 255);

  RowSeparatorColor := BGRA(30, 30, 30, 255);

  RowColorPlaying := BGRA(22, 131, 216, 200);

  RowColorSelected := RowColorPlaying;

  WT := BGRA(235, 235, 235, 255);
  TitleColor := WT;

  AuthorColor := BGRA(170, 170, 170, 255);
  DurationColor := AuthorColor;

  PlayingTitleColor := BGRA(255, 255, 255, 255);

  BorderColor := ColorToBGRA(ColorToRGB(clScrollBar));
  BorderWidth := 1;
  DrawBorder := True;

  ScrollTrackColor       := BGRA(10, 18, 32, 255);
  ScrollThumbColor       := BGRA(40, 60, 90, 255);
  ScrollThumbActiveColor := BGRA(66, 165, 245, 255);
  ScrollSeparatorColor   := BGRA(40, 60, 90, 128);
end;

procedure TZXTuneList.ApplyLightTheme;
var
  HighlightBGRA: TBGRAPixel;
  WT: TBGRAPixel;
  BG: TBGRAPixel;
begin
  Color          := clWhite;
  BG             := BGRA(255, 255, 255, 255);
  ListBackground := BG;
  AlternateColors := True;

  RowColorEven := BG;
  RowColorOdd  := BGRA(246, 246, 246, 255);

  RowSeparatorColor := BGRA(228, 228, 228, 255);

  HighlightBGRA := ColorToBGRA(ColorToRGB(clHighlight));

  RowColorPlaying := BGRA(
    HighlightBGRA.red,
    HighlightBGRA.green,
    HighlightBGRA.blue,
    180
  );

  RowColorSelected := BGRA(
    Min(255, (HighlightBGRA.red   + 255 * 3) div 4),
    Min(255, (HighlightBGRA.green + 255 * 3) div 4),
    Min(255, (HighlightBGRA.blue  + 255 * 3) div 4),
    200
  );

  WT := ColorToBGRA(ColorToRGB(clWindowText));
  TitleColor := WT;

  AuthorColor := BGRA(
    (WT.red   * 65 + BG.red   * 35) div 100,
    (WT.green * 65 + BG.green * 35) div 100,
    (WT.blue  * 65 + BG.blue  * 35) div 100,
    255
  );
  DurationColor := AuthorColor;

  PlayingTitleColor := BGRA(255, 255, 255, 255);

  BorderColor := ColorToBGRA(ColorToRGB(clScrollBar));
  BorderWidth := 1;
  DrawBorder := True;

  ScrollTrackColor       := BGRA(240, 240, 240, 255);
  ScrollThumbColor       := BGRA(190, 190, 190, 255);
  ScrollThumbActiveColor := HighlightBGRA;
  ScrollSeparatorColor   := BGRA(210, 210, 210, 255);
end;

procedure TZXTuneList.ClearList;
begin
  SetLength(FPlayLists, 0);
  FItemIndex := -1;
  FPlayingIndex := -1;
  FTopIndex := 0;
  FPlayingPath := '';
  FPlayingTrackIndex := -1;
  if FUpdateCount = 0 then
    QueueRedraw;
end;

procedure TZXTuneList.SetPlayingItem(const APath: string; ATrackIndex: Integer);
var
  I: Integer;
begin
  FPlayingPath := APath;
  FPlayingTrackIndex := ATrackIndex;
  FPlayingIndex := -1;
  for I := 0 to High(FPlayLists) do
  begin
    if (FPlayLists[I].Path = FPlayingPath) and
       (FPlayLists[I].TrackIndex = FPlayingTrackIndex) then
    begin
      FPlayingIndex := I;
      Break;
    end;
  end;
  QueueRedraw;
end;

procedure TZXTuneList.SetPlayingItemByIndex(Index: Integer);
var
  PL: ICorePlayList;
begin
  if (Index < 0) or (Index >= Length(FPlayLists)) then
    Exit;

  FItemIndex := Index;
  FPlayingIndex := Index;

  PL := FPlayLists[Index];
  FPlayingPath := PL.Path;
  FPlayingTrackIndex := PL.TrackIndex;

  QueueRedraw;
end;

procedure TZXTuneList.ClearPlayingItem;
begin
  if (FPlayingPath = '') and (FPlayingTrackIndex < 0) then Exit;
  FPlayingPath := '';
  FPlayingTrackIndex := -1;
  QueueRedraw;
end;

procedure TZXTuneList.Next;
var
  NewIndex: Integer;
  PL: ICorePlayList;
begin
  if Length(FPlayLists) = 0 then Exit;

  if FPlayingIndex >= 0 then
    NewIndex := FPlayingIndex + 1
  else
    NewIndex := 0;

  if NewIndex >= Length(FPlayLists) then Exit;

  FItemIndex := NewIndex;
  FPlayingIndex := NewIndex;

  PL := FPlayLists[FPlayingIndex];
  QueueRedraw;

  if Assigned(FOnTrackDblClick) then
    FOnTrackDblClick(Self, PL.Path, PL.TrackIndex);
end;

procedure TZXTuneList.Previous;
var
  NewIndex: Integer;
  PL: ICorePlayList;
begin
  if Length(FPlayLists) = 0 then Exit;

  if FPlayingIndex >= 0 then
    NewIndex := FPlayingIndex - 1
  else
    NewIndex := 0;

  if NewIndex < 0 then Exit;

  FItemIndex := NewIndex;
  FPlayingIndex := NewIndex;

  PL := FPlayLists[FPlayingIndex];
  QueueRedraw;

  if Assigned(FOnTrackDblClick) then
    FOnTrackDblClick(Self, PL.Path, PL.TrackIndex);
end;

function TZXTuneList.GetPlayList(Index: Integer): ICorePlayList;
begin
  if (Index >= 0) and (Index < Length(FPlayLists)) then
    Result := FPlayLists[Index]
  else
    Result := nil;
end;

function TZXTuneList.GetSelectedPlayList: ICorePlayList;
begin
  if (FItemIndex >= 0) and (FItemIndex < Length(FPlayLists)) then
    Result := FPlayLists[FItemIndex]
  else
    Result := nil;
end;

function TZXTuneList.GetPlayingPlayList: ICorePlayList;
begin
  if (FPlayingIndex >= 0) and (FPlayingIndex < Length(FPlayLists)) then
    Result := FPlayLists[FPlayingIndex]
  else
    Result := nil;
end;

function TZXTuneList.GetSelectedPath: string;
var
  PL: ICorePlayList;
begin
  PL := GetSelectedPlayList;
  if Assigned(PL) then Result := PL.Path else Result := '';
end;

function TZXTuneList.GetSelectedTrackIndex: Integer;
var
  PL: ICorePlayList;
begin
  PL := GetSelectedPlayList;
  if Assigned(PL) then Result := PL.TrackIndex else Result := -1;
end;

function TZXTuneList.GetSelectedDurationMs: Int64;
begin
  if (FItemIndex >= 0) and (FItemIndex < Length(FPlayLists)) then
    Result := FPlayLists[FItemIndex].DurationMs
  else
    Result := 0;
end;

function TZXTuneList.GetLoadSucces: Boolean;
begin
  Result := FLoadSuccess;
end;

function TZXTuneList.IsPlayingItem(Index: Integer): Boolean;
begin
  Result := False;
  if not FActive then Exit;
  if FPlayingIndex < 0 then Exit;
  if (Index < 0) or (Index >= Length(FPlayLists)) then Exit;
  Result := (Index = FPlayingIndex);
end;

procedure TZXTuneList.SetTitleColor(Value: TBGRAPixel);
begin
  FTitleColor := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetShowPlayingViz(Value: Boolean);
begin
  if FShowPlayingViz <> Value then
  begin
    FShowPlayingViz := Value;
    QueueRedraw;
  end;
end;

procedure TZXTuneList.SetFillPlay(AValue: Boolean);
begin
  if FFillPlay = AValue then Exit;
  FFillPlay := AValue;
  QueueRedraw;
end;

procedure TZXTuneList.SetPlayingVizColor(const Value: TBGRAPixel);
begin
  FPlayingVizColor := Value;
  QueueRedraw;
end;

procedure TZXTuneList.SetPlayingVizFillColor(const Value: TBGRAPixel);
begin
  FPlayingVizFillColor := Value;
  QueueRedraw;
end;

procedure TZXTuneList.DrawPlayingViz(const R: TRect);
var
  I, X, Y, X2, Y2: Integer;
  Pts: array of TPointF;
  W, H, Level: Single;
  BaseY: Integer;
begin
  if not FShowPlayingViz then Exit;
  if R.Width < 20 then Exit;
  if R.Height < 8 then Exit;

  W := R.Width;
  H := R.Height;

  BaseY := R.Bottom - 2;

  Pts := nil;
  SetLength(Pts, TuneSpectrumBands + 2);
  Pts[0] := PointF(R.Left, BaseY);

  for I := 0 to TuneSpectrumBands - 1 do
  begin
    X := R.Left + Round(I * W / (TuneSpectrumBands - 1));
    Level := FPlayingBands[I];
    Y := BaseY - Round(Max(1.0, Level * (H - 4)));
    Pts[I + 1] := PointF(X, Y);
  end;

  Pts[TuneSpectrumBands + 1] := PointF(R.Right, BaseY);

  Bitmap.FillPolyAntialias(Pts, FPlayingVizFillColor);

  for I := 0 to TuneSpectrumBands - 2 do
  begin
    X  := R.Left + Round(I * W / (TuneSpectrumBands - 1));
    Y  := BaseY - Round(Max(1.0, FPlayingBands[I] * (H - 4)));
    X2 := R.Left + Round((I + 1) * W / (TuneSpectrumBands - 1));
    Y2 := BaseY - Round(Max(1.0, FPlayingBands[I + 1] * (H - 4)));
    Bitmap.DrawLineAntialias(X, Y, X2, Y2, FPlayingVizColor, 1);
  end;
end;

procedure TZXTuneList.UpdatePlayingBands(const Bands: array of Single);
var
  I, N: Integer;
begin
  if not FActive then Exit;
  if FPlayingIndex < 0 then Exit;
  N := Length(Bands);
  if N > TuneSpectrumBands then N := TuneSpectrumBands;
  for I := 0 to N - 1 do
    FPlayingBands[I] := EnsureRange(Bands[I], 0, 1);
  if N < TuneSpectrumBands then
    for I := N to TuneSpectrumBands - 1 do
      FPlayingBands[I] := 0;
  QueueRedraw;
end;

end.
