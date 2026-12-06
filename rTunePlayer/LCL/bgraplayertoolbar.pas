unit BGRAPlayerToolbar;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Graphics, Math, Types, Forms, ExtCtrls,
  BGRABitmap, BGRABitmapTypes, BGRASVG,
  BGRAVirtualScreen,
  LCLType, LCLIntf,
  Slider;

const
  SHUFFLE_SVG =
    '<svg fill="#000000" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">' +
    '<path d="M18.71 14.29a1 1 0 0 0-1.42 1.42l.29.29H16a4 4 0 0 1 0-8h1.59l-.3.29a1 1 0 0 0 0 1.42A1 1 0 0 0 18 10a1 1 0 0 0 .71-.29l2-2A1 1 0 0 0 21 7a1 1 0 0 0-.29-.71l-2-2a1 1 0 0 0-1.42 1.42l.29.29H16a6 6 0 0 0-5 2.69A6 6 0 0 0 6 6H4a1 1 0 0 0 0 2h2a4 4 0 0 1 0 8H4a1 1 0 0 0 0 2h2a6 6 0 0 0 5-2.69A6 6 0 0 0 16 18h1.59l-.3.29a1 1 0 0 0 0 1.42A1 1 0 0 0 18 20a1 1 0 0 0 .71-.29l2-2A1 1 0 0 0 21 17a1 1 0 0 0-.29-.71z"/>' +
    '</svg>';

  REPEAT_SVG =
      '<svg fill="#000000" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">' +
      '<path d="M17.91 5h-12l1.3-1.29a1 1 0 0 0-1.42-1.42l-3 3a1 1 0 0 0 0 1.42l3 3a1 1 0 0 0 1.42 0 1 1 0 0 0 0-1.42L5.91 7h12a1.56 1.56 0 0 1 1.59 1.53V11a1 1 0 0 0 2 0V8.53A3.56 3.56 0 0 0 17.91 5z"/>' +
      '<path d="M18.21 14.29a1 1 0 0 0-1.42 1.42l1.3 1.29h-12a1.56 1.56 0 0 1-1.59-1.53V13a1 1 0 0 0-2 0v2.47A3.56 3.56 0 0 0 6.09 19h12l-1.3 1.29a1 1 0 0 0 0 1.42 1 1 0 0 0 1.42 0l3-3a1 1 0 0 0 0-1.42z"/>' +
      '</svg>';

  MUTE_SVG =
    '<svg fill="#000000" viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">' +
    '<path d="M17 21a1.06 1.06 0 0 1-.57-.17L10 16.43H5a1 1 0 0 1-1-1V8.57a1 1 0 0 1 1-1h5l6.41-4.4A1 1 0 0 1 18 4v16a1 1 0 0 1-1 1z"/>' +
    '</svg>';

  SLIDER_ACCENT_R = 0;
  SLIDER_ACCENT_G = 90;
  SLIDER_ACCENT_B = 158;

type
  TPlayerButton = (
    pbPrev, pbPlayPause, pbStop, pbNext,
    pbRepeat, pbShuffle, pbMute, pbVolumeDown, pbVolumeUp
  );
  TPlayerButtons = set of TPlayerButton;

  TPlayerButtonEvent   = procedure(Sender: TObject; AButton: TPlayerButton) of object;
  TPlayerVolumeEvent   = procedure(Sender: TObject; AVolume: Integer) of object;
  TPlayerPositionEvent = procedure(Sender: TObject; APosition: Integer) of object;

  TBGRAPlayerToolbar = class(TBGRAVirtualScreen)
  private
    FButtons: TPlayerButtons;
    FButtonSize: Integer;
    FSpacing: Integer;
    FMargin: Integer;
    FBigButtonSize: Integer;

    FPressedButton: TPlayerButton;
    FPressedValid: Boolean;

    FPlaying: Boolean;
    FMuted: Boolean;
    FRepeatOn: Boolean;
    FRepeatCount: Integer;
    FShuffleOn: Boolean;

    FVolume: Single;

    FVolSlider: TSlider;
    FPosSlider: TSlider;

    FAnimTimer: TTimer;
    FHotAnim: array[TPlayerButton] of Integer;
    FHotAnimTarget: array[TPlayerButton] of Integer;
    FActiveAnim: array[TPlayerButton] of Integer;
    FActiveAnimTarget: array[TPlayerButton] of Integer;

    FPosition: Integer;
    FDuration: Integer;
    FShowPositionSlider: Boolean;
    FPositionSliderHeight: Integer;

    FShowVolumeSlider: Boolean;

    { Доступность кнопок навигации. }
    FCanPrev: Boolean;
    FCanNext: Boolean;
    FCanPlay: Boolean;

    FOnButtonClick: TPlayerButtonEvent;
    FOnVolumeChange: TPlayerVolumeEvent;
    FOnPositionChange: TPlayerPositionEvent;

    FBgColor: TBGRAPixel;
    FSeparatorColor: TBGRAPixel;
    FBtnBorder: TBGRAPixel;
    FBtnBgNormal: TBGRAPixel;
    FBtnBgHot: TBGRAPixel;
    FBtnBgPressed: TBGRAPixel;
    FBtnBgAccent: TBGRAPixel;
    FGlyphNormal: TBGRAPixel;
    FGlyphActive: TBGRAPixel;
    FGlyphDisabled: TBGRAPixel;
    FPositionText: TBGRAPixel;

    function  GetIsDraggingPosition: Boolean;
    function  IsButtonEnabled(AButton: TPlayerButton): Boolean;

    procedure SetButtonSize(Value: Integer);
    procedure SetSpacing(Value: Integer);
    procedure SetMargin(Value: Integer);
    procedure SetBigButtonSize(Value: Integer);
    procedure SetVolume(Value: Single);
    procedure SetVolumePercent(Value: Integer);
    function  GetVolumePercent: Integer;
    procedure SetPlaying(Value: Boolean);
    procedure SetMuted(Value: Boolean);
    procedure SetRepeatOn(Value: Boolean);
    procedure SetRepeatCount(Value: Integer);
    procedure SetShuffleOn(Value: Boolean);
    procedure SetShowVolumeSlider(Value: Boolean);
    procedure SetPosition(Value: Integer);
    procedure SetDuration(Value: Integer);
    procedure SetShowPositionSlider(Value: Boolean);
    procedure SetPositionSliderHeight(Value: Integer);
    procedure SetCanPrev(Value: Boolean);
    procedure SetCanNext(Value: Boolean);
    procedure SetCanPlay(Value: Boolean);

    procedure RecalcHeight;
    procedure UpdateSliderBounds;

    function  ButtonRect(AButton: TPlayerButton): TRect;
    function  ButtonAtPos(X, Y: Integer; out AFound: Boolean): TPlayerButton;
    function  ButtonVisible(AButton: TPlayerButton): Boolean;
    function  VolumeSliderRect: TRect;
    function  PositionSliderRect: TRect;

    procedure DrawButton(AButton: TPlayerButton);
    procedure DrawGlyph(AButton: TPlayerButton; const R: TRect;
      AColor: TBGRAPixel);

    procedure AnimTimerTick(Sender: TObject);
    procedure OnVolumeSliderChanged(Sender: TObject; NewPos: Integer);
    procedure OnPositionSliderChanged(Sender: TObject; NewPos: Integer);
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState;
      X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState;
      X, Y: Integer); override;
    procedure MouseLeave; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure ApplySystemColors;

    property Volume: Single read FVolume write SetVolume;
    property VolumePercent: Integer read GetVolumePercent write SetVolumePercent;
    property Playing: Boolean read FPlaying write SetPlaying;
    property Muted: Boolean read FMuted write SetMuted;
    property RepeatOn: Boolean read FRepeatOn write SetRepeatOn;
    property ShuffleOn: Boolean read FShuffleOn write SetShuffleOn;
    property Position: Integer read FPosition write SetPosition;
    property Duration: Integer read FDuration write SetDuration;

    property IsDraggingPosition: Boolean read GetIsDraggingPosition;

    { Доступность навигации. Если False — кнопка приглушена и не кликается. }
    property CanPrev: Boolean read FCanPrev write SetCanPrev;
    property CanNext: Boolean read FCanNext write SetCanNext;
    property CanPlay: Boolean read FCanPlay write SetCanPlay;
  published
    property Buttons: TPlayerButtons read FButtons write FButtons;
    property ButtonSize: Integer read FButtonSize write SetButtonSize default 36;
    property BigButtonSize: Integer read FBigButtonSize write SetBigButtonSize default 46;
    property Spacing: Integer read FSpacing write SetSpacing default 8;
    property Margin: Integer read FMargin write SetMargin default 10;
    property ShowVolumeSlider: Boolean read FShowVolumeSlider
      write SetShowVolumeSlider default True;
    property ShowPositionSlider: Boolean read FShowPositionSlider
      write SetShowPositionSlider default True;
    property PositionSliderHeight: Integer read FPositionSliderHeight
      write SetPositionSliderHeight default 32;

    property OnButtonClick: TPlayerButtonEvent
      read FOnButtonClick write FOnButtonClick;
    property OnVolumeChange: TPlayerVolumeEvent
      read FOnVolumeChange write FOnVolumeChange;
    property OnPositionChange: TPlayerPositionEvent
      read FOnPositionChange write FOnPositionChange;

    property PopupMenu;
    property Align;
    property Anchors;
    property Constraints;
  end;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('Media', [TBGRAPlayerToolbar]);
end;

function FormatTime(Milliseconds: Integer): string;
var
  TotalSec, M, S: Integer;
begin
  if Milliseconds < 0 then Milliseconds := 0;
  TotalSec := Milliseconds div 1000;
  M := TotalSec div 60;
  S := TotalSec mod 60;
  Result := Format('%.2d:%.2d', [M, S]);
end;

function LerpColor(C1, C2: TBGRAPixel; T: Single): TBGRAPixel;
begin
  if T < 0 then T := 0;
  if T > 1 then T := 1;
  Result.red   := Round(C1.red   + (C2.red   - C1.red)   * T);
  Result.green := Round(C1.green + (C2.green - C1.green) * T);
  Result.blue  := Round(C1.blue  + (C2.blue  - C1.blue)  * T);
  Result.alpha := Round(C1.alpha + (C2.alpha - C1.alpha) * T);
end;

constructor TBGRAPlayerToolbar.Create(AOwner: TComponent);
var
  B: TPlayerButton;
begin
  inherited Create(AOwner);

  FButtons := [pbPrev, pbPlayPause, pbStop, pbNext, pbMute];
  FButtonSize := 36;
  FBigButtonSize := 46;
  FSpacing := 8;
  FMargin := 10;

  FPressedValid := False;
  FPlaying := False;
  FMuted := False;
  FRepeatOn := False;
  FRepeatCount := 0;
  FShuffleOn := False;
  FVolume := 0.8;
  FShowVolumeSlider := True;

  FPosition := 0;
  FDuration := 0;
  FShowPositionSlider := True;
  FPositionSliderHeight := 32;

  FCanPrev := False;
  FCanNext := False;
  FCanPlay := False;

  for B := Low(TPlayerButton) to High(TPlayerButton) do
  begin
    FHotAnim[B] := 0;
    FHotAnimTarget[B] := 0;
    FActiveAnim[B] := 0;
    FActiveAnimTarget[B] := 0;
  end;

  Width := 560;
  TabStop := False;
  BitmapAutoScale := False;

  FVolSlider := TSlider.Create(Self);
  FVolSlider.Parent := Self;
  FVolSlider.Orientation := pbHorizontal;
  FVolSlider.MinValue := 0;
  FVolSlider.MaxValue := 100;
  FVolSlider.Value := Round(FVolume * 100);
  FVolSlider.Smooth := True;
  FVolSlider.ShowTicks := False;
  FVolSlider.OnPositionChanged := @OnVolumeSliderChanged;

  FPosSlider := TSlider.Create(Self);
  FPosSlider.Parent := Self;
  FPosSlider.Orientation := pbHorizontal;
  FPosSlider.MinValue := 0;
  FPosSlider.MaxValue := 1000;
  FPosSlider.Value := 0;
  FPosSlider.Smooth := False;
  FPosSlider.ShowTicks := False;
  FPosSlider.OnPositionChanged := @OnPositionSliderChanged;

  FAnimTimer := TTimer.Create(Self);
  FAnimTimer.Interval := 15;
  FAnimTimer.Enabled := True;
  FAnimTimer.OnTimer := @AnimTimerTick;

  RecalcHeight;
  ApplySystemColors;
end;

destructor TBGRAPlayerToolbar.Destroy;
begin
  FreeAndNil(FAnimTimer);
  FreeAndNil(FVolSlider);
  FreeAndNil(FPosSlider);
  inherited Destroy;
end;

{ --- Доступность кнопок --- }

function TBGRAPlayerToolbar.IsButtonEnabled(AButton: TPlayerButton): Boolean;
begin
  case AButton of
    pbPrev:             Result := FCanPrev;
    pbNext:             Result := FCanNext;
    pbPlayPause, pbStop: Result := FCanPlay;
  else
    Result := True;   // repeat/shuffle/mute/volume — всегда
  end;
end;

procedure TBGRAPlayerToolbar.SetCanPrev(Value: Boolean);
begin
  if FCanPrev <> Value then begin FCanPrev := Value; Invalidate; end;
end;

procedure TBGRAPlayerToolbar.SetCanNext(Value: Boolean);
begin
  if FCanNext <> Value then begin FCanNext := Value; Invalidate; end;
end;

procedure TBGRAPlayerToolbar.SetCanPlay(Value: Boolean);
begin
  if FCanPlay <> Value then begin FCanPlay := Value; Invalidate; end;
end;

procedure TBGRAPlayerToolbar.RecalcHeight;
begin
  Height := FBigButtonSize + FMargin * 2;
end;

procedure TBGRAPlayerToolbar.UpdateSliderBounds;
var
  R: TRect;
begin
  if Assigned(FPosSlider) then
  begin
    if FShowPositionSlider then
    begin
      R := PositionSliderRect;
      FPosSlider.Visible := (R.Right > R.Left) and (R.Bottom > R.Top);
      if FPosSlider.Visible then
        FPosSlider.BoundsRect := R;
    end
    else
      FPosSlider.Visible := False;
  end;

  if Assigned(FVolSlider) then
  begin
    if FShowVolumeSlider then
    begin
      R := VolumeSliderRect;
      FVolSlider.Visible := (R.Right > R.Left) and (R.Bottom > R.Top);
      if FVolSlider.Visible then
        FVolSlider.BoundsRect := R;
    end
    else
      FVolSlider.Visible := False;
  end;
end;

procedure TBGRAPlayerToolbar.SetButtonSize(Value: Integer);
begin
  if Value < 16 then Value := 16;
  if FButtonSize <> Value then begin FButtonSize := Value; Invalidate; end;
end;

procedure TBGRAPlayerToolbar.SetBigButtonSize(Value: Integer);
begin
  if Value < 16 then Value := 16;
  if FBigButtonSize <> Value then
  begin
    FBigButtonSize := Value;
    RecalcHeight;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.SetSpacing(Value: Integer);
begin
  if Value < 0 then Value := 0;
  if FSpacing <> Value then begin FSpacing := Value; Invalidate; end;
end;

procedure TBGRAPlayerToolbar.SetMargin(Value: Integer);
begin
  if Value < 0 then Value := 0;
  if FMargin <> Value then
  begin
    FMargin := Value;
    RecalcHeight;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.SetShowVolumeSlider(Value: Boolean);
begin
  if FShowVolumeSlider <> Value then
  begin
    FShowVolumeSlider := Value;
    UpdateSliderBounds;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.SetShowPositionSlider(Value: Boolean);
begin
  if FShowPositionSlider <> Value then
  begin
    FShowPositionSlider := Value;
    RecalcHeight;
    UpdateSliderBounds;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.SetPositionSliderHeight(Value: Integer);
begin
  if Value < 24 then Value := 24;
  if FPositionSliderHeight <> Value then
  begin
    FPositionSliderHeight := Value;
    UpdateSliderBounds;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.SetVolume(Value: Single);
begin
  Value := EnsureRange(Value, 0, 1);
  if Abs(FVolume - Value) > 0.0001 then
  begin
    FVolume := Value;
    if Assigned(FVolSlider) and (FVolSlider.Value <> Round(FVolume * 100)) then
      FVolSlider.Value := Round(FVolume * 100);
    Invalidate;
    if Assigned(FOnVolumeChange) then
      FOnVolumeChange(Self, Round(FVolume * 100));
  end;
end;

procedure TBGRAPlayerToolbar.SetVolumePercent(Value: Integer);
begin
  if Value < 0 then Value := 0;
  if Value > 100 then Value := 100;
  SetVolume(Value / 100);
end;

function TBGRAPlayerToolbar.GetVolumePercent: Integer;
begin
  Result := Round(FVolume * 100);
end;

procedure TBGRAPlayerToolbar.SetPosition(Value: Integer);
var
  NewSliderValue: Integer;
begin
  if FDuration > 0 then
    Value := EnsureRange(Value, 0, FDuration)
  else if Value < 0 then
    Value := 0;

  if FPosition <> Value then
  begin
    FPosition := Value;
    if Assigned(FPosSlider) then
    begin
      if FDuration > 0 then
        NewSliderValue := Round(FPosition / FDuration * 1000)
      else
        NewSliderValue := 0;
      if FPosSlider.Value <> NewSliderValue then
        FPosSlider.Value := NewSliderValue;
    end;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.SetDuration(Value: Integer);
begin
  if Value < 0 then Value := 0;
  if FDuration <> Value then
  begin
    FDuration := Value;
    if (FDuration > 0) and (FPosition > FDuration) then
      FPosition := FDuration;
    if Assigned(FPosSlider) then
      if FDuration > 0 then
        FPosSlider.Value := Round(FPosition / FDuration * 1000)
      else
        FPosSlider.Value := 0;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.SetPlaying(Value: Boolean);
begin
  if FPlaying <> Value then
  begin
    FPlaying := Value;
    FActiveAnimTarget[pbPlayPause] := Ord(Value) * 100;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.SetMuted(Value: Boolean);
begin
  if FMuted <> Value then
  begin
    FMuted := Value;
    FActiveAnimTarget[pbMute] := Ord(Value) * 100;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.SetRepeatOn(Value: Boolean);
begin
  if FRepeatOn <> Value then
  begin
    FRepeatOn := Value;
    FActiveAnimTarget[pbRepeat] := Ord(Value) * 100;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.SetRepeatCount(Value: Integer);
begin
  if Value < 0 then Value := 0;
  if Value > 4 then Value := 4;
  FRepeatCount := Value;
end;

procedure TBGRAPlayerToolbar.SetShuffleOn(Value: Boolean);
begin
  if FShuffleOn <> Value then
  begin
    FShuffleOn := Value;
    FActiveAnimTarget[pbShuffle] := Ord(Value) * 100;
    Invalidate;
  end;
end;

function TBGRAPlayerToolbar.GetIsDraggingPosition: Boolean;
begin
  Result := Assigned(FPosSlider) and FPosSlider.IsUserDragging;
end;

procedure TBGRAPlayerToolbar.OnVolumeSliderChanged(Sender: TObject; NewPos: Integer);
begin
  FVolume := EnsureRange(NewPos / 100, 0, 1);
  Invalidate;
  if Assigned(FOnVolumeChange) then
    FOnVolumeChange(Self, NewPos);
end;

procedure TBGRAPlayerToolbar.OnPositionSliderChanged(Sender: TObject; NewPos: Integer);
begin
  if FDuration > 0 then
    FPosition := Round(NewPos / 1000 * FDuration)
  else
    FPosition := NewPos;
  Invalidate;
  if Assigned(FOnPositionChange) then
    FOnPositionChange(Self, FPosition);
end;

function TBGRAPlayerToolbar.ButtonVisible(AButton: TPlayerButton): Boolean;
begin
  Result := AButton in FButtons;
end;

function TBGRAPlayerToolbar.ButtonRect(AButton: TPlayerButton): TRect;
var
  B: TPlayerButton;
  X, S, TopY, AreaH, Y: Integer;
  RightX: Integer;
begin
  TopY := FMargin;
  AreaH := ClientHeight - FMargin * 2;
  Result := Rect(0, 0, 0, 0);

  X := FMargin;
  for B := Low(TPlayerButton) to pbNext do
  begin
    if not ButtonVisible(B) then Continue;
    if B = pbPlayPause then S := FBigButtonSize else S := FButtonSize;
    Y := TopY + (AreaH - S) div 2;
    if B = AButton then
    begin
      Result := Rect(X, Y, X + S, Y + S);
      Exit;
    end;
    Inc(X, S + FSpacing);
  end;

  RightX := ClientWidth - FMargin;
  if FShowVolumeSlider then
    Dec(RightX, 100 + FSpacing);

  for B := High(TPlayerButton) downto pbRepeat do
  begin
    if not ButtonVisible(B) then Continue;
    S := FButtonSize;
    Dec(RightX, S);
    Y := TopY + (AreaH - S) div 2;
    if B = AButton then
    begin
      Result := Rect(RightX, Y, RightX + S, Y + S);
      Exit;
    end;
    Dec(RightX, FSpacing);
  end;
end;

function TBGRAPlayerToolbar.PositionSliderRect: TRect;
const
  LabelW = 46;
var
  LeftGroupEnd, RightGroupStart, H, Y: Integer;
  B: TPlayerButton;
  S: Integer;
begin
  LeftGroupEnd := FMargin;
  for B := Low(TPlayerButton) to pbNext do
    if ButtonVisible(B) then
    begin
      if B = pbPlayPause then S := FBigButtonSize else S := FButtonSize;
      Inc(LeftGroupEnd, S + FSpacing);
    end;

  RightGroupStart := ClientWidth - FMargin;
  if FShowVolumeSlider then Dec(RightGroupStart, 100 + FSpacing);
  for B := High(TPlayerButton) downto pbRepeat do
    if ButtonVisible(B) then
      Dec(RightGroupStart, FButtonSize + FSpacing);

  H := FPositionSliderHeight;
  Y := (ClientHeight - H) div 2;

  Result := Rect(LeftGroupEnd + FSpacing + LabelW, Y,
                 RightGroupStart - FSpacing - LabelW, Y + H);
end;

function TBGRAPlayerToolbar.VolumeSliderRect: TRect;
var
  H, Y: Integer;
begin
  if not FShowVolumeSlider then Exit(Rect(0, 0, 0, 0));
  H := 32;
  Y := (ClientHeight - H) div 2;
  Result := Rect(ClientWidth - FMargin - 90, Y, ClientWidth - FMargin - 10, Y + H);
end;

function TBGRAPlayerToolbar.ButtonAtPos(X, Y: Integer;
  out AFound: Boolean): TPlayerButton;
var
  B: TPlayerButton;
  R: TRect;
begin
  AFound := False;
  Result := pbPlayPause;
  for B := Low(TPlayerButton) to High(TPlayerButton) do
  begin
    if not ButtonVisible(B) then Continue;
    if not IsButtonEnabled(B) then Continue;   // недоступные не ловят клик
    R := ButtonRect(B);
    if (R.Right <= R.Left) or (R.Bottom <= R.Top) then Continue;
    if (X >= R.Left) and (X < R.Right) and (Y >= R.Top) and (Y < R.Bottom) then
    begin
      Result := B;
      AFound := True;
      Exit;
    end;
  end;
end;

procedure TBGRAPlayerToolbar.AnimTimerTick(Sender: TObject);
var
  B: TPlayerButton;
  ChangedC: Boolean;

  procedure StepAnim(var Cur, Target: Integer);
  begin
    if Cur = Target then Exit;
    if Cur < Target then
    begin
      Inc(Cur, 14);
      if Cur > Target then Cur := Target;
    end
    else
    begin
      Dec(Cur, 14);
      if Cur < Target then Cur := Target;
    end;
    ChangedC := True;
  end;

begin
  ChangedC := False;
  for B := Low(TPlayerButton) to High(TPlayerButton) do
  begin
    StepAnim(FHotAnim[B], FHotAnimTarget[B]);
    StepAnim(FActiveAnim[B], FActiveAnimTarget[B]);
  end;
  if ChangedC then Invalidate;
end;

procedure TBGRAPlayerToolbar.Paint;
var
  B: TPlayerButton;
  R, SR, TextR: TRect;
  Txt: string;
begin
  UpdateSliderBounds;

  inherited Paint;
  if (Bitmap = nil) or (Bitmap.Width <= 0) or (Bitmap.Height <= 0) then Exit;

  Bitmap.FillRect(0, 0, Bitmap.Width, Bitmap.Height, FBgColor, dmSet);
  Bitmap.Rectangle(0, 0, Bitmap.Width, Bitmap.Height, FSeparatorColor, dmSet);

  if FShowPositionSlider and FPosSlider.Visible then
  begin
    SR := FPosSlider.BoundsRect;

    Bitmap.FontName := 'default';
    Bitmap.FontHeight := -14;
    Bitmap.FontStyle := [];

    Txt := FormatTime(FPosition);
    TextR := Rect(FMargin, SR.Top, SR.Left - 4, SR.Bottom);
    Bitmap.TextRect(TextR, Txt, taRightJustify, tlCenter, FPositionText);

    Txt := FormatTime(FDuration);
    TextR := Rect(SR.Right + 4, SR.Top, ClientWidth - FMargin, SR.Bottom);
    Bitmap.TextRect(TextR, Txt, taLeftJustify, tlCenter, FPositionText);
  end;

  for B := Low(TPlayerButton) to High(TPlayerButton) do
  begin
    if not ButtonVisible(B) then Continue;
    R := ButtonRect(B);
    if (R.Right <= R.Left) or (R.Bottom <= R.Top) then Continue;
    DrawButton(B);
  end;

  Bitmap.Draw(Canvas, 0, 0, True);
end;

procedure TBGRAPlayerToolbar.DrawButton(AButton: TPlayerButton);
var
  R: TRect;
  CX, CY, Rad: Single;
  BgCol, GlyphCol: TBGRAPixel;
  Pressed, Active, BtnEnabled: Boolean;
  T: Single;
begin
  R := ButtonRect(AButton);
  if (R.Right <= R.Left) or (R.Bottom <= R.Top) then Exit;

  CX := (R.Left + R.Right) / 2;
  CY := (R.Top + R.Bottom) / 2;
  Rad := R.Width / 2;

  BtnEnabled := IsButtonEnabled(AButton);
  Pressed := BtnEnabled and FPressedValid and (FPressedButton = AButton);

  Active := False;
  case AButton of
    pbPlayPause: Active := FPlaying;
    pbMute:      Active := FMuted;
    pbRepeat:    Active := FRepeatOn;
    pbShuffle:   Active := FShuffleOn;
  end;

  BgCol := FBtnBgNormal;
  GlyphCol := FGlyphNormal;

  if Active then
  begin
    T := FActiveAnim[AButton] / 100;
    BgCol := LerpColor(FBtnBgNormal, FBtnBgAccent, T);
    GlyphCol := LerpColor(FGlyphNormal, FGlyphActive, T);
  end;

  if FHotAnim[AButton] > 0 then
  begin
    T := FHotAnim[AButton] / 100;
    if Active then
      BgCol := LerpColor(BgCol, BGRA(255, 255, 255, 255), T * 0.25)
    else
    begin
      BgCol := LerpColor(BgCol, FBtnBgHot, T);
      GlyphCol := LerpColor(GlyphCol, FGlyphActive, T);
    end;
  end;

  if Pressed then
  begin
    Rad := Rad * 0.94;
    case AButton of
      pbPlayPause, pbMute, pbRepeat, pbShuffle:
        BgCol := LerpColor(BgCol, FBtnBgAccent, 0.4);
    else
      BgCol := LerpColor(BgCol, FBtnBgPressed, 0.6);
    end;
    GlyphCol := FGlyphActive;
  end;

  { Недоступная кнопка — приглушённая, глиф серый. }
  if not BtnEnabled then
  begin
    BgCol.alpha := BgCol.alpha div 3;
    GlyphCol := FGlyphDisabled;
    GlyphCol.alpha := 160;
  end;

  Bitmap.FillEllipseAntialias(CX, CY, Rad, Rad, BgCol);
  Bitmap.EllipseAntialias(CX, CY, Rad, Rad, FBtnBorder, 1.5);

  DrawGlyph(AButton, R, GlyphCol);
end;

function RenderSVGToBitmap(const ASVG: string;
  AW, AH: Integer; AColor: TBGRAPixel): TBGRABitmap;
var
  Svg: TBGRASVG;
  S: string;
begin
  S := StringReplace(ASVG, '#000000',
    Format('#%.2x%.2x%.2x', [AColor.red, AColor.green, AColor.blue]),
    [rfReplaceAll]);

  Svg := TBGRASVG.CreateFromString(S);
  try
    Result := TBGRABitmap.Create(AW, AH);
    Svg.StretchDraw(Result.Canvas2D, 0, 0, AW, AH, True);
  finally
    Svg.Free;
  end;
end;

procedure TBGRAPlayerToolbar.DrawGlyph(AButton: TPlayerButton; const R: TRect;
  AColor: TBGRAPixel);
var
  Bmp: TBGRABitmap;
  CX, CY, S: Single;
  Pts: array[0..2] of TPointF;
begin
  CX := (R.Left + R.Right) / 2;
  CY := (R.Top + R.Bottom) / 2;
  S := R.Width * 0.28;

  case AButton of
    pbPlayPause:
      begin
        if FPlaying then
        begin
          Bitmap.FillRect(
            Round(CX - S * 0.6), Round(CY - S),
            Round(CX - S * 0.15), Round(CY + S), AColor, dmSet);
          Bitmap.FillRect(
            Round(CX + S * 0.15), Round(CY - S),
            Round(CX + S * 0.6), Round(CY + S), AColor, dmSet);
        end
        else
        begin
          Pts[0] := PointF(CX - S * 0.6, CY - S);
          Pts[1] := PointF(CX + S * 0.9, CY);
          Pts[2] := PointF(CX - S * 0.6, CY + S);
          Bitmap.FillPolyAntialias(Pts, AColor);
        end;
      end;
    pbStop:
      Bitmap.FillRect(
        Round(CX - S * 0.7), Round(CY - S * 0.7),
        Round(CX + S * 0.7), Round(CY + S * 0.7), AColor, dmSet);

    pbPrev:
      begin
        Bitmap.FillRect(
          Round(CX - S * 0.9), Round(CY - S * 0.8),
          Round(CX - S * 0.6), Round(CY + S * 0.8), AColor, dmSet);
        Pts[0] := PointF(CX + S * 0.9, CY - S * 0.8);
        Pts[1] := PointF(CX - S * 0.5, CY);
        Pts[2] := PointF(CX + S * 0.9, CY + S * 0.8);
        Bitmap.FillPolyAntialias(Pts, AColor);
      end;
    pbNext:
      begin
        Pts[0] := PointF(CX - S * 0.9, CY - S * 0.8);
        Pts[1] := PointF(CX + S * 0.5, CY);
        Pts[2] := PointF(CX - S * 0.9, CY + S * 0.8);
        Bitmap.FillPolyAntialias(Pts, AColor);
        Bitmap.FillRect(
          Round(CX + S * 0.6), Round(CY - S * 0.8),
          Round(CX + S * 0.9), Round(CY + S * 0.8), AColor, dmSet);
      end;
    pbRepeat:
      begin
        Bmp := RenderSVGToBitmap(REPEAT_SVG, R.Width - 10, R.Height - 10, AColor);
        try
          Bitmap.PutImage(R.Left + 5, R.Top + 5, Bmp, dmDrawWithTransparency);
        finally
          Bmp.Free;
        end;
      end;
    pbShuffle:
      begin
        Bmp := RenderSVGToBitmap(SHUFFLE_SVG, R.Width - 6, R.Height - 6, AColor);
        try
          Bitmap.PutImage(R.Left + 3, R.Top + 3, Bmp, dmDrawWithTransparency);
        finally
          Bmp.Free;
        end;
      end;
    pbMute:
      begin
        Bmp := RenderSVGToBitmap(MUTE_SVG, R.Width - 10, R.Height - 10, AColor);
        try
          Bitmap.PutImage(R.Left + 5, R.Top + 5, Bmp, dmDrawWithTransparency);
        finally
          Bmp.Free;
        end;

        if FMuted then
        begin
          Bitmap.DrawLineAntialias(
            CX - S * 1.0, CY - S * 1.0,
            CX + S * 1.0, CY + S * 1.0,
            AColor, 2.2);
          Bitmap.DrawLineAntialias(
            CX + S * 1.0, CY - S * 1.0,
            CX - S * 1.0, CY + S * 1.0,
            AColor, 2.2);
        end;
      end;
    pbVolumeDown:
      Bitmap.DrawLineAntialias(CX - S * 0.8, CY, CX + S * 0.8, CY,
        AColor, 2.5);
    pbVolumeUp:
      begin
        Bitmap.DrawLineAntialias(CX - S * 0.8, CY, CX + S * 0.8, CY,
          AColor, 2.5);
        Bitmap.DrawLineAntialias(CX, CY - S * 0.8, CX, CY + S * 0.8,
          AColor, 2.5);
      end;
  end;
end;

procedure TBGRAPlayerToolbar.MouseDown(Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  B: TPlayerButton;
  Found: Boolean;
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;

  B := ButtonAtPos(X, Y, Found);
  if Found then
  begin
    FPressedButton := B;
    FPressedValid := True;
    FHotAnimTarget[B] := 100;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  B: TPlayerButton;
  Found: Boolean;
  NeedsRedraw: Boolean;
  HotPos: TPlayerButton;
begin
  inherited MouseMove(Shift, X, Y);
  NeedsRedraw := False;

  B := ButtonAtPos(X, Y, Found);

  for HotPos := Low(TPlayerButton) to High(TPlayerButton) do
  begin
    if Found and (HotPos = B) then
    begin
      if FHotAnimTarget[HotPos] <> 100 then
      begin
        FHotAnimTarget[HotPos] := 100;
        NeedsRedraw := True;
      end;
    end
    else if FHotAnimTarget[HotPos] <> 0 then
    begin
      FHotAnimTarget[HotPos] := 0;
      NeedsRedraw := True;
    end;
  end;

  if Found then
    Screen.Cursor := crHandPoint
  else
    Screen.Cursor := crDefault;

  if NeedsRedraw then Invalidate;
end;

procedure TBGRAPlayerToolbar.MouseUp(Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  B: TPlayerButton;
  Found: Boolean;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;

  if FPressedValid then
  begin
    B := ButtonAtPos(X, Y, Found);
    if Found and (B = FPressedButton) then
    begin
      case B of
        pbPlayPause: SetPlaying(not FPlaying);
        pbMute:      SetMuted(not FMuted);
        pbRepeat:    SetRepeatOn(not FRepeatOn);
        pbShuffle:   SetShuffleOn(not FShuffleOn);
      end;
      if Assigned(FOnButtonClick) then FOnButtonClick(Self, B);
    end;
    FPressedValid := False;
    Invalidate;
  end;
end;

procedure TBGRAPlayerToolbar.MouseLeave;
var
  B: TPlayerButton;
  NeedsRedraw: Boolean;
begin
  inherited MouseLeave;
  FPressedValid := False;
  NeedsRedraw := False;
  for B := Low(TPlayerButton) to High(TPlayerButton) do
    if FHotAnimTarget[B] <> 0 then
    begin
      FHotAnimTarget[B] := 0;
      NeedsRedraw := True;
    end;
  Screen.Cursor := crDefault;
  if NeedsRedraw then Invalidate;
end;

procedure TBGRAPlayerToolbar.Resize;
begin
  inherited Resize;
  UpdateSliderBounds;
end;

procedure TBGRAPlayerToolbar.ApplySystemColors;
begin
  Self.Color := ColorToBGRA(ColorToRGB(clBtnFace));

  FBgColor        := ColorToBGRA(ColorToRGB(clBtnFace));
  FSeparatorColor := ColorToBGRA(ColorToRGB(clScrollBar));

  FBtnBgNormal    := ColorToBGRA(ColorToRGB(clBtnFace));
  FBtnBgHot       := ColorToBGRA(ColorToRGB(clHighlight));
  FBtnBgPressed   := ColorToBGRA(ColorToRGB(clBtnShadow));
  FBtnBgAccent    := BGRA(SLIDER_ACCENT_R, SLIDER_ACCENT_G, SLIDER_ACCENT_B, 255);

  FBtnBorder      := BGRA(128, 128, 128, 120);

  FGlyphNormal    := ColorToBGRA(ColorToRGB(clBtnText));
  FGlyphActive    := BGRA(255, 255, 255, 255);
  FGlyphDisabled  := ColorToBGRA(ColorToRGB(clBtnShadow));

  FPositionText   := ColorToBGRA(ColorToRGB(clBtnText));

  Invalidate;
end;

end.
