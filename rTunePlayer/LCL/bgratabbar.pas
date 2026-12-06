unit BGRATabBar;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Graphics, Math, Types,
  BGRABitmap, BGRABitmapTypes,
  BGRAVirtualScreen,
  LCLType, LCLIntf, LMessages, Forms;

type
  TTabDrawStateItem = (tdsSelected, tdsHot, tdsFocused);
  TTabDrawState = set of TTabDrawStateItem;

  TTabCloseEvent = procedure(Sender: TObject; AIndex: Integer; var AllowClose: Boolean) of object;
  TTabChangeEvent = procedure(Sender: TObject; AIndex: Integer) of object;
  TTabAddEvent = procedure(Sender: TObject) of object;
  TTabReorderEvent = procedure(Sender: TObject; AOldIndex, ANewIndex: Integer) of object;

  { TBGRATabBar }

  TBGRATabBar = class(TBGRAVirtualScreen)
  private
    FTabHeight: Integer;
    FTabMinWidth: Integer;
    FTabMaxWidth: Integer;
    FTabPadding: Integer;
    FTabSpacing: Integer;
    FCloseButtonSize: Integer;
    FCloseButtonMargin: Integer;
    FShowCloseButtons: Boolean;
    FShowAddButton: Boolean;
    FAddButtonWidth: Integer;

    FItemIndex: Integer;
    FPlayingIndex: Integer;
    FHotIndex: Integer;
    FHotCloseIndex: Integer;
    FClosePressedIndex: Integer;
    FDragIndex: Integer;
    FDragStartX: Integer;
    FDragStartY: Integer;
    FIsDragging: Boolean;
    FDropIndex: Integer;

    FScrollOffset: Integer;
    FScrollStep: Integer;

    FTabs: TStringList;
    FTabWidths: array of Integer;

    FNeedsRedraw: Boolean;

    { Цвета }
    FBarBackground: TBGRAPixel;
    FBarSeparator: TBGRAPixel;

    FTabBgNormal: TBGRAPixel;
    FTabBgHot: TBGRAPixel;
    FTabBgSelected: TBGRAPixel;

    FTabTextNormal: TBGRAPixel;
    FTabTextSelected: TBGRAPixel;

    FTabBorder: TBGRAPixel;

    FCloseBgHot: TBGRAPixel;
    FCloseGlyph: TBGRAPixel;

    FAddBgHot: TBGRAPixel;
    FAddGlyph: TBGRAPixel;

    FScrollBg: TBGRAPixel;
    FScrollBgHot: TBGRAPixel;
    FScrollArrow: TBGRAPixel;

    FDropIndicator: TBGRAPixel;

    FOnTabClose: TTabCloseEvent;
    FOnTabChange: TTabChangeEvent;
    FOnTabAdd: TTabAddEvent;
    FOnTabReorder: TTabReorderEvent;

    procedure SetItemIndex(Value: Integer);
    procedure SetPlayingIndex(Value: Integer);
    procedure SetTabHeight(Value: Integer);
    procedure SetShowCloseButtons(Value: Boolean);
    procedure SetShowAddButton(Value: Boolean);
    procedure SetScrollStep(Value: Integer);

    procedure QueueRedraw;

    procedure RecalcTabWidths;
    function  TotalTabsWidth: Integer;
    function  TabRect(Index: Integer): TRect;
    function  CloseButtonRect(Index: Integer): TRect;
    function  AddButtonRect: TRect;
    function  LeftScrollRect: TRect;
    function  RightScrollRect: TRect;
    function  TabAtPos(X, Y: Integer): Integer;
    function  CloseButtonAtPos(X, Y: Integer): Integer;
    procedure EnsureVisible(Index: Integer);
    procedure ClampScroll;
    function  CanScrollLeft: Boolean;
    function  CanScrollRight: Boolean;
    procedure ScrollTabsBy(Delta: Integer);

  protected
    procedure Paint; override;
    procedure RedrawBitmapContent; override;

    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseLeave; override;
    function  DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
      MousePos: TPoint): Boolean; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;

    procedure DrawTab(Index: Integer; const R: TRect; State: TTabDrawState);
    procedure DrawCloseGlyph(const R: TRect; AColor: TBGRAPixel);
    procedure DrawAddGlyph(const R: TRect; AColor: TBGRAPixel);
    procedure DrawArrowGlyph(const R: TRect; AColor: TBGRAPixel; Right: Boolean);

  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    function  AddTab(const ACaption: string): Integer;
    procedure InsertTab(AIndex: Integer; const ACaption: string);
    procedure DeleteTab(AIndex: Integer);
    procedure ClearTabs;
    procedure MoveTab(AOldIndex, ANewIndex: Integer);

    function  GetTabCaption(AIndex: Integer): string;
    procedure SetTabCaption(AIndex: Integer; const ACaption: string);

    procedure Refresh;

    procedure ApplySystemColors;
    procedure ApplyDarkTheme;
    procedure ApplyLightTheme;

    property Tabs: TStringList read FTabs;

    { Цвета — TBGRAPixel нельзя публиковать, поэтому public }
    property BarBackground: TBGRAPixel read FBarBackground write FBarBackground;
    property BarSeparator: TBGRAPixel read FBarSeparator write FBarSeparator;
    property TabBgNormal: TBGRAPixel read FTabBgNormal write FTabBgNormal;
    property TabBgHot: TBGRAPixel read FTabBgHot write FTabBgHot;
    property TabBgSelected: TBGRAPixel read FTabBgSelected write FTabBgSelected;
    property TabTextNormal: TBGRAPixel read FTabTextNormal write FTabTextNormal;
    property TabTextSelected: TBGRAPixel read FTabTextSelected write FTabTextSelected;
    property TabBorder: TBGRAPixel read FTabBorder write FTabBorder;
    property CloseBgHot: TBGRAPixel read FCloseBgHot write FCloseBgHot;
    property CloseGlyph: TBGRAPixel read FCloseGlyph write FCloseGlyph;
    property AddBgHot: TBGRAPixel read FAddBgHot write FAddBgHot;
    property AddGlyph: TBGRAPixel read FAddGlyph write FAddGlyph;
    property ScrollBg: TBGRAPixel read FScrollBg write FScrollBg;
    property ScrollBgHot: TBGRAPixel read FScrollBgHot write FScrollBgHot;
    property ScrollArrow: TBGRAPixel read FScrollArrow write FScrollArrow;
    property DropIndicator: TBGRAPixel read FDropIndicator write FDropIndicator;

  published
    property ItemIndex: Integer read FItemIndex write SetItemIndex default -1;
    property PlayingIndex: Integer read FPlayingIndex write SetPlayingIndex default -1;
    property TabHeight: Integer read FTabHeight write SetTabHeight default 28;
    property TabMinWidth: Integer read FTabMinWidth write FTabMinWidth default 60;
    property TabMaxWidth: Integer read FTabMaxWidth write FTabMaxWidth default 200;
    property TabPadding: Integer read FTabPadding write FTabPadding default 10;
    property TabSpacing: Integer read FTabSpacing write FTabSpacing default 2;
    property CloseButtonSize: Integer read FCloseButtonSize write FCloseButtonSize default 14;
    property CloseButtonMargin: Integer read FCloseButtonMargin write FCloseButtonMargin default 4;
    property ShowCloseButtons: Boolean read FShowCloseButtons write SetShowCloseButtons default True;
    property ShowAddButton: Boolean read FShowAddButton write SetShowAddButton default True;
    property AddButtonWidth: Integer read FAddButtonWidth write FAddButtonWidth default 28;
    property ScrollStep: Integer read FScrollStep write SetScrollStep default 60;

    property OnTabClose: TTabCloseEvent read FOnTabClose write FOnTabClose;
    property OnTabChange: TTabChangeEvent read FOnTabChange write FOnTabChange;
    property OnTabAdd: TTabAddEvent read FOnTabAdd write FOnTabAdd;
    property OnTabReorder: TTabReorderEvent read FOnTabReorder write FOnTabReorder;
  end;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('Media', [TBGRATabBar]);
end;

{ TBGRATabBar }

constructor TBGRATabBar.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);

  FTabHeight := 28;
  FTabMinWidth := 60;
  FTabMaxWidth := 200;
  FTabPadding := 10;
  FTabSpacing := 2;
  FCloseButtonSize := 14;
  FCloseButtonMargin := 4;
  FShowCloseButtons := True;
  FShowAddButton := True;
  FAddButtonWidth := 28;
  FScrollStep := 60;

  FItemIndex := -1;
  FPlayingIndex := -1;
  FHotIndex := -1;
  FHotCloseIndex := -1;
  FClosePressedIndex := -1;
  FDragIndex := -1;
  FDropIndex := -1;
  FIsDragging := False;
  FScrollOffset := 0;

  FTabs := TStringList.Create;
  SetLength(FTabWidths, 0);

  FNeedsRedraw := True;

  Height := FTabHeight + 2;
  Width := 300;
  TabStop := True;
  Self.Color := clBlack;
  BitmapAutoScale := False;

  ApplyDarkTheme;
end;

destructor TBGRATabBar.Destroy;
begin
  FTabs.Free;
  SetLength(FTabWidths, 0);
  inherited Destroy;
end;

procedure TBGRATabBar.QueueRedraw;
begin
  FNeedsRedraw := True;
  Invalidate;
end;

procedure TBGRATabBar.Refresh;
begin
  QueueRedraw;
end;

{ --- Сеттеры --- }

procedure TBGRATabBar.SetItemIndex(Value: Integer);
begin
  if (Value < -1) or (Value >= FTabs.Count) then Exit;
  if FItemIndex = Value then Exit;
  FItemIndex := Value;
  EnsureVisible(FItemIndex);
  QueueRedraw;
  if Assigned(FOnTabChange) then FOnTabChange(Self, FItemIndex);
end;

procedure TBGRATabBar.SetPlayingIndex(Value: Integer);
begin
  if Value < -1 then Value := -1;
  if Value >= FTabs.Count then Value := -1;
  if FPlayingIndex = Value then Exit;
  FPlayingIndex := Value;
  QueueRedraw;
end;

procedure TBGRATabBar.SetTabHeight(Value: Integer);
begin
  if Value < 16 then Value := 16;
  if FTabHeight <> Value then
  begin
    FTabHeight := Value;
    Height := FTabHeight + 2;
    RecalcTabWidths;
    QueueRedraw;
  end;
end;

procedure TBGRATabBar.SetShowCloseButtons(Value: Boolean);
begin
  if FShowCloseButtons <> Value then
  begin
    FShowCloseButtons := Value;
    RecalcTabWidths;
    QueueRedraw;
  end;
end;

procedure TBGRATabBar.SetShowAddButton(Value: Boolean);
begin
  if FShowAddButton <> Value then
  begin
    FShowAddButton := Value;
    QueueRedraw;
  end;
end;

procedure TBGRATabBar.SetScrollStep(Value: Integer);
begin
  if Value < 1 then Value := 1;
  FScrollStep := Value;
end;

{ --- Геометрия --- }

procedure TBGRATabBar.RecalcTabWidths;
var
  I, W, WNormal, WBold: Integer;
  Bmp: TBGRABitmap;
  Extra: Integer;
begin
  SetLength(FTabWidths, FTabs.Count);
  if FTabs.Count = 0 then Exit;

  Bmp := TBGRABitmap.Create(1, 1);
  try
    Bmp.FontName := 'default';
    Bmp.FontHeight := -15;

    if FShowCloseButtons then
      Extra := FCloseButtonSize + FCloseButtonMargin * 2
    else
      Extra := 0;

    for I := 0 to FTabs.Count - 1 do
    begin
      Bmp.FontStyle := [];
      WNormal := Bmp.TextSize(FTabs[I]).cx;
      Bmp.FontStyle := [fsBold];
      WBold := Bmp.TextSize(FTabs[I]).cx;

      W := Max(WNormal, WBold) + FTabPadding * 2 + Extra;
      if W < FTabMinWidth then W := FTabMinWidth;
      if W > FTabMaxWidth then W := FTabMaxWidth;
      FTabWidths[I] := W;
    end;
  finally
    Bmp.Free;
  end;
end;

function TBGRATabBar.TotalTabsWidth: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(FTabWidths) do
  begin
    Inc(Result, FTabWidths[I]);
    if I < High(FTabWidths) then Inc(Result, FTabSpacing);
  end;
end;

function TBGRATabBar.TabRect(Index: Integer): TRect;
var
  I, X: Integer;
begin
  X := -FScrollOffset;
  for I := 0 to Index - 1 do
  begin
    Inc(X, FTabWidths[I] + FTabSpacing);
  end;
  Result := Rect(X, 1, X + FTabWidths[Index], 1 + FTabHeight);
end;

function TBGRATabBar.CloseButtonRect(Index: Integer): TRect;
var
  TR: TRect;
  Size: Integer;
begin
  TR := TabRect(Index);
  Size := FCloseButtonSize;
  Result.Right := TR.Right - FCloseButtonMargin;
  Result.Left := Result.Right - Size;
  Result.Top := TR.Top + (TR.Height - Size) div 2;
  Result.Bottom := Result.Top + Size;
end;

function TBGRATabBar.AddButtonRect: TRect;
var
  X: Integer;
begin
  X := TotalTabsWidth - FScrollOffset + FTabSpacing;
  Result := Rect(X, 1, X + FAddButtonWidth, 1 + FTabHeight);
end;

function TBGRATabBar.LeftScrollRect: TRect;
begin
  Result := Rect(0, 1, 20, 1 + FTabHeight);
end;

function TBGRATabBar.RightScrollRect: TRect;
begin
  Result := Rect(ClientWidth - 20, 1, ClientWidth, 1 + FTabHeight);
end;

function TBGRATabBar.CanScrollLeft: Boolean;
begin
  Result := FScrollOffset > 0;
end;

function TBGRATabBar.CanScrollRight: Boolean;
var
  TotalW, AddW: Integer;
begin
  TotalW := TotalTabsWidth;
  if FShowAddButton then AddW := FAddButtonWidth + FTabSpacing else AddW := 0;
  Result := (TotalW + AddW - FScrollOffset) > (ClientWidth - 20);
end;

procedure TBGRATabBar.ClampScroll;
var
  TotalW, AddW, MaxOff: Integer;
begin
  TotalW := TotalTabsWidth;
  if FShowAddButton then AddW := FAddButtonWidth + FTabSpacing else AddW := 0;
  MaxOff := TotalW + AddW - (ClientWidth - 40);
  if MaxOff < 0 then MaxOff := 0;
  if FScrollOffset > MaxOff then FScrollOffset := MaxOff;
  if FScrollOffset < 0 then FScrollOffset := 0;
end;

procedure TBGRATabBar.ScrollTabsBy(Delta: Integer);
begin
  FScrollOffset := FScrollOffset + Delta;
  ClampScroll;
  QueueRedraw;
end;

procedure TBGRATabBar.EnsureVisible(Index: Integer);
var
  TR: TRect;
  LeftLimit, RightLimit: Integer;
begin
  if (Index < 0) or (Index >= FTabs.Count) then Exit;
  TR := TabRect(Index);
  LeftLimit := 20;
  RightLimit := ClientWidth - 20;
  if FShowAddButton then Dec(RightLimit, FAddButtonWidth + FTabSpacing);

  if TR.Left < LeftLimit then
    ScrollTabsBy(TR.Left - LeftLimit)
  else if TR.Right > RightLimit then
    ScrollTabsBy(TR.Right - RightLimit);
end;

function TBGRATabBar.TabAtPos(X, Y: Integer): Integer;
var
  I, XPos: Integer;
  TR: TRect;
begin
  Result := -1;
  if (Y < 1) or (Y > 1 + FTabHeight) then Exit;

  XPos := -FScrollOffset;
  for I := 0 to FTabs.Count - 1 do
  begin
    TR := Rect(XPos, 1, XPos + FTabWidths[I], 1 + FTabHeight);
    if (X >= TR.Left) and (X < TR.Right) then
    begin
      Result := I;
      Exit;
    end;
    Inc(XPos, FTabWidths[I] + FTabSpacing);
  end;
end;

function TBGRATabBar.CloseButtonAtPos(X, Y: Integer): Integer;
var
  I: Integer;
  CR: TRect;
begin
  Result := -1;
  if not FShowCloseButtons then Exit;
  for I := 0 to FTabs.Count - 1 do
  begin
    CR := CloseButtonRect(I);
    if (X >= CR.Left) and (X < CR.Right) and (Y >= CR.Top) and (Y < CR.Bottom) then
    begin
      Result := I;
      Exit;
    end;
  end;
end;

{ --- Отрисовка --- }

procedure TBGRATabBar.Paint;
begin
  if FNeedsRedraw then
  begin
    RedrawBitmapContent;
    FNeedsRedraw := False;
  end;
  inherited Paint;
end;

procedure TBGRATabBar.RedrawBitmapContent;
var
  I: Integer;
  TR: TRect;
  State: TTabDrawState;
  BmpW, BmpH: Integer;
  CX, CY, R: Single;
begin
  if Bitmap = nil then Exit;

  BmpW := Bitmap.Width;
  BmpH := Bitmap.Height;

  Bitmap.FillRect(0, 0, BmpW, BmpH, FBarBackground, dmSet);

  Bitmap.FontName := 'default';
  Bitmap.FontHeight := -14;

  { Нижняя разделительная линия — ДО вкладок, чтобы активная закрасила её под собой }
  Bitmap.DrawLine(0, BmpH - 1, BmpW, BmpH - 1, FBarSeparator, True);

  { Вкладки }
  for I := 0 to FTabs.Count - 1 do
  begin
    TR := TabRect(I);
    if (TR.Right < 0) or (TR.Left > BmpW) then Continue;

    State := [];
    if I = FItemIndex then Include(State, tdsSelected);
    if I = FHotIndex then Include(State, tdsHot);

    DrawTab(I, TR, State);
  end;

  { Индикатор drop при drag }
  if FIsDragging and (FDropIndex >= 0) and (FDropIndex <= FTabs.Count) then
  begin
    if FDropIndex < FTabs.Count then
    begin
      TR := TabRect(FDropIndex);
      Bitmap.FillRect(TR.Left - 2, TR.Top, TR.Left, TR.Bottom, FDropIndicator, dmSet);
    end
    else if FTabs.Count > 0 then
    begin
      TR := TabRect(FTabs.Count - 1);
      Bitmap.FillRect(TR.Right, TR.Top, TR.Right + 2, TR.Bottom, FDropIndicator, dmSet);
    end;
  end;

  { Кнопка "+" — круглый фон только при hover }
  if FShowAddButton then
  begin
    TR := AddButtonRect;
    if (TR.Left < BmpW) and (TR.Right > 0) then
    begin
      if FHotIndex = -2 then
      begin
        CX := (TR.Left + TR.Right) / 2;
        CY := (TR.Top + TR.Bottom) / 2;
        R  := Min(TR.Width, TR.Height) / 2 - 2;
        Bitmap.FillEllipseAntialias(CX, CY, R, R, FAddBgHot);
        DrawAddGlyph(TR, BGRA(255, 255, 255, 255));
      end
      else
        DrawAddGlyph(TR, FAddGlyph);
    end;
  end;

  { Кнопки прокрутки — круглый фон при hover, цвет как у "+" }
  if CanScrollLeft then
  begin
    TR := LeftScrollRect;
    CX := (TR.Left + TR.Right) / 2;
    CY := (TR.Top + TR.Bottom) / 2;
    R  := Min(TR.Width, TR.Height) / 2 - 2;
    if FHotIndex = -3 then
      Bitmap.FillEllipseAntialias(CX, CY, R, R, FAddBgHot)
    else
      Bitmap.FillEllipseAntialias(CX, CY, R, R, FScrollBg);
    DrawArrowGlyph(TR, FScrollArrow, False);
  end;

  if CanScrollRight then
  begin
    TR := RightScrollRect;
    CX := (TR.Left + TR.Right) / 2;
    CY := (TR.Top + TR.Bottom) / 2;
    R  := Min(TR.Width, TR.Height) / 2 - 2;
    if FHotIndex = -4 then
      Bitmap.FillEllipseAntialias(CX, CY, R, R, FAddBgHot)
    else
      Bitmap.FillEllipseAntialias(CX, CY, R, R, FScrollBg);
    DrawArrowGlyph(TR, FScrollArrow, True);
  end;
end;

procedure TBGRATabBar.DrawTab(Index: Integer; const R: TRect; State: TTabDrawState);
var
  BgColor: TBGRAPixel;
  TxtColor: TBGRAPixel;
  TxtR: TRect;
  CloseR: TRect;
  TabCaption: string;
  Style: TTextStyle;
begin
  { Цвет фона вкладки }
  if tdsSelected in State then
    BgColor := FTabBgSelected
  else if (tdsHot in State) or (Index = FDragIndex) then
    BgColor := FTabBgHot
  else
    BgColor := FTabBgNormal;

  Bitmap.FillRect(R.Left, R.Top, R.Right, R.Bottom, BgColor, dmSet);
  { Рамка вкладки: верх, левая, правая. Нижняя НЕ рисуется —
    её роль выполняет разделительная линия бара (FBarSeparator). }
  Bitmap.DrawLine(R.Left, R.Top, R.Right - 1, R.Top, FTabBorder, True);
  Bitmap.DrawLine(R.Left, R.Top, R.Left, R.Bottom - 1, FTabBorder, True);
  Bitmap.DrawLine(R.Right - 1, R.Top, R.Right - 1, R.Bottom - 1, FTabBorder, True);

  { Текст }
  if tdsSelected in State then
    TxtColor := FTabTextSelected
  else
    TxtColor := FTabTextNormal;

  TxtR := R;
  Inc(TxtR.Left, FTabPadding);
  if FShowCloseButtons then
    Dec(TxtR.Right, FCloseButtonSize + FCloseButtonMargin * 2)
  else
    Dec(TxtR.Right, FTabPadding);

  Bitmap.FontHeight := -15;
  { Жирный текст для вкладки с активным плейлистом }
  if Index = FPlayingIndex then
    Bitmap.FontStyle := [fsBold]
  else
    Bitmap.FontStyle := [];

  TabCaption := FTabs[Index];

  FillChar(Style, SizeOf(Style), 0);
  Style.Alignment    := taLeftJustify;
  Style.Layout       := tlCenter;
  Style.SingleLine   := True;
  Style.Clipping     := True;
  Style.Opaque       := False;
  Style.SystemFont   := False;
  Style.RightToLeft  := False;
  Style.EndEllipsis  := True;

  Bitmap.TextRect(TxtR, TxtR.Left, TxtR.Top, TabCaption, Style, TxtColor);

  { Сброс стиля, чтобы не влиять на дальнейшую отрисовку }
  Bitmap.FontStyle := [];

  { Кнопка закрытия — круглый фон, в нажатом состоянии чуть меньше }
  if FShowCloseButtons then
  begin
    CloseR := CloseButtonRect(Index);
    if Index = FHotCloseIndex then
    begin
      if Index = FClosePressedIndex then
        Bitmap.FillEllipseAntialias(
          (CloseR.Left + CloseR.Right) / 2,
          (CloseR.Top + CloseR.Bottom) / 2,
          CloseR.Width / 2 - 1,
          CloseR.Height / 2 - 1,
          FCloseBgHot)
      else
        Bitmap.FillEllipseAntialias(
          (CloseR.Left + CloseR.Right) / 2,
          (CloseR.Top + CloseR.Bottom) / 2,
          CloseR.Width / 2, CloseR.Height / 2,
          FCloseBgHot);
      DrawCloseGlyph(CloseR, BGRA(255, 255, 255, 255));
    end
    else
      DrawCloseGlyph(CloseR, FCloseGlyph);
  end;

  { Затираем нижнюю границу под активной вкладкой — разделитель не должен проходить }
  if tdsSelected in State then
    Bitmap.FillRect(R.Left + 1, R.Bottom - 1, R.Right - 1, R.Bottom + 1, BgColor, dmSet);
end;

procedure TBGRATabBar.DrawCloseGlyph(const R: TRect; AColor: TBGRAPixel);
var
  CX, CY, S: Integer;
begin
  { Крестик строго по центру кнопки }
  CX := (R.Left + R.Right) div 2;
  CY := (R.Top + R.Bottom) div 2;
  S := 3;
  Bitmap.DrawLineAntialias(CX - S, CY - S, CX + S, CY + S, AColor, 1.5);
  Bitmap.DrawLineAntialias(CX + S, CY - S, CX - S, CY + S, AColor, 1.5);
end;

procedure TBGRATabBar.DrawAddGlyph(const R: TRect; AColor: TBGRAPixel);
var
  CX, CY, S: Integer;
begin
  CX := (R.Left + R.Right) div 2;
  CY := (R.Top + R.Bottom) div 2;
  S := 5;
  Bitmap.DrawLineAntialias(CX - S, CY, CX + S, CY, AColor, 1.5);
  Bitmap.DrawLineAntialias(CX, CY - S, CX, CY + S, AColor, 1.5);
end;

procedure TBGRATabBar.DrawArrowGlyph(const R: TRect; AColor: TBGRAPixel; Right: Boolean);
var
  CX, CY, S: Integer;
  Pts: array[0..2] of TPointF;
begin
  CX := (R.Left + R.Right) div 2;
  CY := (R.Top + R.Bottom) div 2;
  S := 5;
  if Right then
  begin
    Pts[0] := PointF(CX - S div 2, CY - S);
    Pts[1] := PointF(CX + S div 2, CY);
    Pts[2] := PointF(CX - S div 2, CY + S);
  end
  else
  begin
    Pts[0] := PointF(CX + S div 2, CY - S);
    Pts[1] := PointF(CX - S div 2, CY);
    Pts[2] := PointF(CX + S div 2, CY + S);
  end;
  Bitmap.FillPolyAntialias(Pts, AColor);
end;

{ --- Мышь --- }

procedure TBGRATabBar.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
  LR, RR: TRect;
  AR: TRect;
begin
  inherited MouseDown(Button, Shift, X, Y);

  if CanFocus and not Focused then SetFocus;
  if Button <> mbLeft then Exit;

  { Левая стрелка }
  LR := LeftScrollRect;
  if CanScrollLeft and (X >= LR.Left) and (X < LR.Right) and (Y >= LR.Top) and (Y < LR.Bottom) then
  begin
    FHotIndex := -1;
    ScrollTabsBy(-FScrollStep);
    Exit;
  end;

  { Правая стрелка }
  RR := RightScrollRect;
  if CanScrollRight and (X >= RR.Left) and (X < RR.Right) and (Y >= RR.Top) and (Y < RR.Bottom) then
  begin
    FHotIndex := -1;
    ScrollTabsBy(FScrollStep);
    Exit;
  end;

  { Кнопка "+" }
  if FShowAddButton then
  begin
    AR := AddButtonRect;
    if (X >= AR.Left) and (X < AR.Right) and (Y >= AR.Top) and (Y < AR.Bottom) then
    begin
      FHotIndex := -1;
      QueueRedraw;
      if Assigned(FOnTabAdd) then FOnTabAdd(Self);
      Exit;
    end;
  end;

  { Кнопка закрытия }
  Idx := CloseButtonAtPos(X, Y);
  if Idx >= 0 then
  begin
    FClosePressedIndex := Idx;
    QueueRedraw;
    Exit;
  end;

  { Клик по вкладке }
  Idx := TabAtPos(X, Y);
  if Idx >= 0 then
  begin
    ItemIndex := Idx;
    FDragIndex := Idx;
    FDragStartX := X;
    FDragStartY := Y;
    FIsDragging := False;
    FDropIndex := -1;
    QueueRedraw;
  end;
end;

procedure TBGRATabBar.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  NewHot, NewHotClose: Integer;
  NewDrop: Integer;
  LR, RR, AR: TRect;
begin
  inherited MouseMove(Shift, X, Y);

  { Drag-переупорядочивание }
  if (ssLeft in Shift) and (FDragIndex >= 0) then
  begin
    if not FIsDragging and (Abs(X - FDragStartX) > 6) then
    begin
      FIsDragging := True;
      Screen.Cursor := crDrag;
    end;
    if FIsDragging then
    begin
      NewDrop := FTabs.Count;
      if FTabs.Count > 0 then
      begin
        if X < TabRect(0).Left + TabRect(0).Width div 2 then
          NewDrop := 0
        else
        begin
          NewDrop := FTabs.Count;
          for NewDrop := 0 to FTabs.Count - 1 do
          begin
            if X < TabRect(NewDrop).Left + TabRect(NewDrop).Width div 2 then
              Break;
          end;
        end;
      end;
      if FDropIndex <> NewDrop then
      begin
        FDropIndex := NewDrop;
        QueueRedraw;
      end;
    end;
    Exit;
  end;

  { Hot-трекинг }
  NewHot := TabAtPos(X, Y);
  NewHotClose := CloseButtonAtPos(X, Y);

  if (NewHot < 0) and FShowAddButton then
  begin
    AR := AddButtonRect;
    if (X >= AR.Left) and (X < AR.Right) and (Y >= AR.Top) and (Y < AR.Bottom) then
      NewHot := -2;
  end;

  if NewHot < 0 then
  begin
    LR := LeftScrollRect;
    if CanScrollLeft and (X >= LR.Left) and (X < LR.Right) and (Y >= LR.Top) and (Y < LR.Bottom) then
      NewHot := -3;
  end;

  if NewHot < 0 then
  begin
    RR := RightScrollRect;
    if CanScrollRight and (X >= RR.Left) and (X < RR.Right) and (Y >= RR.Top) and (Y < RR.Bottom) then
      NewHot := -4;
  end;

  if (FHotIndex <> NewHot) or (FHotCloseIndex <> NewHotClose) then
  begin
    FHotIndex := NewHot;
    FHotCloseIndex := NewHotClose;
    if NewHotClose >= 0 then
      Screen.Cursor := crHandPoint
    else if NewHot >= 0 then
      Screen.Cursor := crDefault
    else if (NewHot = -2) or (NewHot = -3) or (NewHot = -4) then
      Screen.Cursor := crHandPoint
    else
      Screen.Cursor := crDefault;
    QueueRedraw;
  end;
end;

procedure TBGRATabBar.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Idx: Integer;
  AllowClose: Boolean;
  OldIndex: Integer;
begin
  inherited MouseUp(Button, Shift, X, Y);

  if Button <> mbLeft then Exit;

  { Отпустили кнопку закрытия }
  if FClosePressedIndex >= 0 then
  begin
    Idx := FClosePressedIndex;
    FClosePressedIndex := -1;
    if (CloseButtonAtPos(X, Y) = Idx) then
    begin
      AllowClose := True;
      if Assigned(FOnTabClose) then FOnTabClose(Self, Idx, AllowClose);
      if AllowClose then DeleteTab(Idx);
    end
    else
      QueueRedraw;
    Exit;
  end;

  { Завершение drag }
  if FIsDragging and (FDragIndex >= 0) then
  begin
    OldIndex := FDragIndex;
    Idx := FDropIndex;
    FIsDragging := False;
    FDragIndex := -1;
    FDropIndex := -1;
    Screen.Cursor := crDefault;

    if (Idx >= 0) and (Idx <> OldIndex) and (Idx <> OldIndex + 1) then
    begin
      if Idx > OldIndex then Dec(Idx);
      MoveTab(OldIndex, Idx);
      if Assigned(FOnTabReorder) then FOnTabReorder(Self, OldIndex, Idx);
    end;
    QueueRedraw;
    Exit;
  end;

  FDragIndex := -1;
  FIsDragging := False;
  FDropIndex := -1;
  QueueRedraw;
end;

procedure TBGRATabBar.MouseLeave;
begin
  inherited MouseLeave;
  if (FHotIndex <> -1) or (FHotCloseIndex <> -1) then
  begin
    FHotIndex := -1;
    FHotCloseIndex := -1;
    Screen.Cursor := crDefault;
    QueueRedraw;
  end;
end;

function TBGRATabBar.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer;
  MousePos: TPoint): Boolean;
begin
  if WheelDelta > 0 then
    ScrollTabsBy(-FScrollStep)
  else if WheelDelta < 0 then
    ScrollTabsBy(FScrollStep);
  Result := True;
end;

procedure TBGRATabBar.KeyDown(var Key: Word; Shift: TShiftState);
var
  NewIndex: Integer;
  AllowClose: Boolean;
begin
  inherited KeyDown(Key, Shift);
  if FTabs.Count = 0 then Exit;

  case Key of
    VK_LEFT:
      begin
        NewIndex := FItemIndex - 1;
        if NewIndex < 0 then NewIndex := 0;
        ItemIndex := NewIndex;
        Key := 0;
      end;
    VK_RIGHT:
      begin
        NewIndex := FItemIndex + 1;
        if NewIndex >= FTabs.Count then NewIndex := FTabs.Count - 1;
        ItemIndex := NewIndex;
        Key := 0;
      end;
    VK_HOME:
      begin
        ItemIndex := 0;
        Key := 0;
      end;
    VK_END:
      begin
        ItemIndex := FTabs.Count - 1;
        Key := 0;
      end;
    VK_DELETE:
      begin
        if FItemIndex >= 0 then
        begin
          AllowClose := True;
          if Assigned(FOnTabClose) then FOnTabClose(Self, FItemIndex, AllowClose);
          if AllowClose then DeleteTab(FItemIndex);
        end;
        Key := 0;
      end;
    VK_INSERT:
      begin
        if Assigned(FOnTabAdd) then FOnTabAdd(Self);
        Key := 0;
      end;
  end;
end;

{ --- Управление вкладками --- }

function TBGRATabBar.AddTab(const ACaption: string): Integer;
begin
  Result := FTabs.Count;
  FTabs.Add(ACaption);
  RecalcTabWidths;

  { Новая вкладка сразу становится активной }
  FItemIndex := Result;
  EnsureVisible(FItemIndex);
  QueueRedraw;

  if Assigned(FOnTabChange) then FOnTabChange(Self, FItemIndex);
end;

procedure TBGRATabBar.InsertTab(AIndex: Integer; const ACaption: string);
begin
  if (AIndex < 0) or (AIndex > FTabs.Count) then Exit;
  FTabs.Insert(AIndex, ACaption);
  RecalcTabWidths;
  if FItemIndex >= AIndex then Inc(FItemIndex);
  { Вставленная вкладка становится активной }
  FItemIndex := AIndex;
  EnsureVisible(FItemIndex);
  QueueRedraw;
  if Assigned(FOnTabChange) then FOnTabChange(Self, FItemIndex);
end;

procedure TBGRATabBar.DeleteTab(AIndex: Integer);
var
  OldIndex: Integer;
begin
  if (AIndex < 0) or (AIndex >= FTabs.Count) then Exit;

  OldIndex := FItemIndex;
  FTabs.Delete(AIndex);
  RecalcTabWidths;

  if FTabs.Count = 0 then
  begin
    FItemIndex := -1;
    FPlayingIndex := -1;
  end
  else
  begin
    if AIndex < FItemIndex then
      Dec(FItemIndex)
    else if AIndex = FItemIndex then
    begin
      if FItemIndex >= FTabs.Count then FItemIndex := FTabs.Count - 1;
    end;

    if AIndex < FPlayingIndex then
      Dec(FPlayingIndex)
    else if AIndex = FPlayingIndex then
      FPlayingIndex := -1;
  end;

  ClampScroll;
  if (FItemIndex >= 0) then EnsureVisible(FItemIndex);
  QueueRedraw;

  if OldIndex <> FItemIndex then
    if Assigned(FOnTabChange) then FOnTabChange(Self, FItemIndex);
end;

procedure TBGRATabBar.ClearTabs;
begin
  FTabs.Clear;
  SetLength(FTabWidths, 0);
  FItemIndex := -1;
  FPlayingIndex := -1;
  FHotIndex := -1;
  FHotCloseIndex := -1;
  FScrollOffset := 0;
  QueueRedraw;
end;

procedure TBGRATabBar.MoveTab(AOldIndex, ANewIndex: Integer);
var
  S: string;
begin
  if (AOldIndex < 0) or (AOldIndex >= FTabs.Count) then Exit;
  if (ANewIndex < 0) or (ANewIndex >= FTabs.Count) then Exit;
  if AOldIndex = ANewIndex then Exit;

  S := FTabs[AOldIndex];
  FTabs.Delete(AOldIndex);
  FTabs.Insert(ANewIndex, S);
  RecalcTabWidths;

  if FItemIndex = AOldIndex then
    FItemIndex := ANewIndex
  else if (AOldIndex < FItemIndex) and (ANewIndex >= FItemIndex) then
    Dec(FItemIndex)
  else if (AOldIndex > FItemIndex) and (ANewIndex <= FItemIndex) then
    Inc(FItemIndex);

  if FPlayingIndex = AOldIndex then
    FPlayingIndex := ANewIndex
  else if (AOldIndex < FPlayingIndex) and (ANewIndex >= FPlayingIndex) then
    Dec(FPlayingIndex)
  else if (AOldIndex > FPlayingIndex) and (ANewIndex <= FPlayingIndex) then
    Inc(FPlayingIndex);

  EnsureVisible(FItemIndex);
  QueueRedraw;
end;

function TBGRATabBar.GetTabCaption(AIndex: Integer): string;
begin
  if (AIndex >= 0) and (AIndex < FTabs.Count) then
    Result := FTabs[AIndex]
  else
    Result := '';
end;

procedure TBGRATabBar.SetTabCaption(AIndex: Integer; const ACaption: string);
begin
  if (AIndex >= 0) and (AIndex < FTabs.Count) then
  begin
    FTabs[AIndex] := ACaption;
    RecalcTabWidths;
    QueueRedraw;
  end;
end;

{ --- Темы --- }

procedure TBGRATabBar.ApplySystemColors;
var
  BtnFace: TBGRAPixel;
  BtnText: TBGRAPixel;
  BtnShadow: TBGRAPixel;
  BtnHighlight: TBGRAPixel;
  WindowBg: TBGRAPixel;
  WindowText: TBGRAPixel;
  HighlightBGRA: TBGRAPixel;
begin
  Self.Color := clBtnFace;

  BtnFace       := ColorToBGRA(ColorToRGB(clBtnFace));
  BtnText       := ColorToBGRA(ColorToRGB(clBtnText));
  BtnShadow     := ColorToBGRA(ColorToRGB(clBtnShadow));
  BtnHighlight  := ColorToBGRA(ColorToRGB(clBtnHighlight));
  WindowBg      := ColorToBGRA(ColorToRGB(clWindow));
  WindowText    := ColorToBGRA(ColorToRGB(clWindowText));
  HighlightBGRA := ColorToBGRA(ColorToRGB(clHighlight));

  FBarBackground := ColorToBGRA(ColorToRGB(clForm));
  FBarSeparator  := ColorToBGRA(ColorToRGB(clScrollBar));

  FTabBgNormal   := BtnFace;
  FTabBgHot      := BtnHighlight;
  FTabBgSelected := WindowBg;

  FTabTextNormal   := BtnText;
  FTabTextSelected := WindowText;

  FTabBorder       := ColorToBGRA(ColorToRGB(clScrollBar));

  FCloseBgHot      := ColorToBGRA(ColorToRGB(clRed));
  FCloseGlyph      := BtnText;

  FAddBgHot        := HighlightBGRA;
  FAddGlyph        := BtnText;

  FScrollBg        := BtnFace;
  FScrollBgHot     := BtnHighlight;
  FScrollArrow     := BtnText;

  FDropIndicator   := HighlightBGRA;

  QueueRedraw;
end;

procedure TBGRATabBar.ApplyDarkTheme;
begin
  Self.Color := clBlack;

  FBarBackground   := BGRA(14, 23, 42, 255);
  FBarSeparator    := BGRA(40, 60, 90, 255);

  FTabBgNormal     := BGRA(26, 40, 68, 255);
  FTabBgHot        := BGRA(36, 54, 88, 255);
  FTabBgSelected   := BGRA(40, 60, 90, 255);

  FTabTextNormal   := BGRA(200, 200, 200, 255);
  FTabTextSelected := BGRA(255, 255, 255, 255);

  FTabBorder       := BGRA(40, 60, 90, 255);

  FCloseBgHot      := BGRA(200, 60, 60, 255);
  FCloseGlyph      := BGRA(200, 200, 200, 255);

  FAddBgHot        := BGRA(66, 165, 245, 255);
  FAddGlyph        := BGRA(200, 200, 200, 255);

  FScrollBg        := BGRA(20, 32, 55, 255);
  FScrollBgHot     := BGRA(40, 60, 90, 255);
  FScrollArrow     := BGRA(200, 200, 200, 255);

  FDropIndicator   := BGRA(66, 165, 245, 255);

  QueueRedraw;
end;

procedure TBGRATabBar.ApplyLightTheme;
var
  BtnFace: TBGRAPixel;
  BtnText: TBGRAPixel;
  BtnShadow: TBGRAPixel;
  BtnHighlight: TBGRAPixel;
  WindowBg: TBGRAPixel;
  WindowText: TBGRAPixel;
  HighlightBGRA: TBGRAPixel;
begin
  Self.Color := clBtnFace;

  BtnFace       := ColorToBGRA(ColorToRGB(clBtnFace));
  BtnText       := ColorToBGRA(ColorToRGB(clBtnText));
  BtnShadow     := ColorToBGRA(ColorToRGB(clBtnShadow));
  BtnHighlight  := ColorToBGRA(ColorToRGB(clBtnHighlight));
  WindowBg      := ColorToBGRA(ColorToRGB(clWindow));
  WindowText    := ColorToBGRA(ColorToRGB(clWindowText));
  HighlightBGRA := ColorToBGRA(ColorToRGB(clHighlight));

  FBarBackground   := BtnFace;
  FBarSeparator    := BtnShadow;

  FTabBgNormal     := BtnFace;
  FTabBgHot        := BtnHighlight;
  FTabBgSelected   := WindowBg;

  FTabTextNormal   := BtnText;
  FTabTextSelected := WindowText;

  FTabBorder       := BtnShadow;

  FCloseBgHot      := ColorToBGRA(ColorToRGB(clRed));
  FCloseGlyph      := BtnText;

  FAddBgHot        := HighlightBGRA;
  FAddGlyph        := BtnText;

  FScrollBg        := BtnFace;
  FScrollBgHot     := BtnHighlight;
  FScrollArrow     := BtnText;

  FDropIndicator   := HighlightBGRA;

  QueueRedraw;
end;

end.
