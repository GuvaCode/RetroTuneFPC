unit ZXSpectrumView;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Graphics, ExtCtrls, Math, Forms,
   BGRABitmap, BGRABitmapTypes,
   BGRAVirtualScreen,
   RetroTune.Spectrum;

type
  TZXSpectrumStyle = (
    ssBars, ssArea, ssSpectrogram, ssBarsPeak, ssMirror,
    ssRadial, ssLED, ssStereoBars, ssStereoCurve, ssGoniometer, ssVUMeters
  );

var
  RetroAccent     : TBGRAPixel;
  RetroAccentSoft : TBGRAPixel;
  RetroLeft       : TBGRAPixel;
  RetroRight      : TBGRAPixel;
  RetroPeak       : TBGRAPixel;
  RetroClip       : TBGRAPixel;
  RetroGrid       : TBGRAPixel;
  RetroText       : TBGRAPixel;
  RetroTextDim    : TBGRAPixel;
  RetroHistoryBg  : TBGRAPixel;

type

  { TZXSpectrumView }

  TZXSpectrumView = class(TBGRAVirtualScreen)
  private
    FBands: TTuneSpectrum;
    FStereoBands: array[0..1] of TTuneSpectrum;
    FStereoPCM: TTuneStereoWindow;
    FLevels: TTuneStereoLevels;

    FPeaks: TTuneSpectrum;
    FPeakHold: array[0..TuneSpectrumBands - 1] of Integer;

    FAttack: Single;
    FRelease: Single;
    FPeakHoldFrames: Integer;

    FStyle: TZXSpectrumStyle;
    FShowGrid: Boolean;
    FShowPeaks: Boolean;
    FBarGap: Integer;
    FBarRadius: Integer;

    FSampleRate: Integer;

    FBarColor: TBGRAPixel;
    FBarColorHi: TBGRAPixel;
    FBackgroundColor: TBGRAPixel;
    FGridColor: TBGRAPixel;
    FPeakColor: TBGRAPixel;
    FLeftColor: TBGRAPixel;
    FRightColor: TBGRAPixel;
    FClipColor: TBGRAPixel;

    FHistory: array of array of TBGRAPixel;
    FHistoryRows: Integer;
    FHistoryHead: Integer;
    FHistoryValid: Boolean;

    { Навигационные кнопки < > }
    FNavSize: Integer;
    FNavMargin: Integer;
    FNavVisible: Boolean;
    FHotNavPrev: Boolean;
    FHotNavNext: Boolean;
    FNavPressed: Integer;   // -1 = none, 0 = prev, 1 = next

    procedure SetStyle(Value: TZXSpectrumStyle);
    procedure SetBarColor(const Value: TBGRAPixel);
    procedure SetBarColorHi(const Value: TBGRAPixel);
    procedure SetBackgroundColor(const Value: TBGRAPixel);
    procedure SetGridColor(const Value: TBGRAPixel);
    procedure SetPeakColor(const Value: TBGRAPixel);
    procedure SetShowGrid(Value: Boolean);
    procedure SetShowPeaks(Value: Boolean);

    function  GetBand(Index: Integer): Single;
    function  GetPeak(Index: Integer): Single;
    function  GetStereoBand(Channel, Index: Integer): Single;

    procedure SmoothBands(const Target: TTuneSpectrum; var Bands: TTuneSpectrum);
    procedure UpdatePeaks;
    procedure PushHistory;
    function  HistoryColor(Value: Single): TBGRAPixel;

    procedure DrawBackground;
    procedure DrawGrid(W, H: Integer);

    procedure RenderBars(W, H: Single; const Bands: TTuneSpectrum;
      WithPeaks: Boolean);
    procedure RenderArea(W, H: Single);
    procedure RenderSpectrogram(W, H: Single);
    procedure RenderMirror(W, H: Single);
    procedure RenderRadial(W, H: Single);
    procedure RenderLED(W, H: Single);
    procedure RenderStereoBars(W, H: Single);
    procedure RenderStereoCurve(W, H: Single);
    procedure RenderGoniometer(W, H: Single);
    procedure RenderVUMeters(W, H: Single);

    { --- Навигация по стилям --- }
    function  NavPrevRect: TRect;
    function  NavNextRect: TRect;
    function  NavButtonAt(X, Y: Integer): Integer;
    procedure NavPrevStyle;
    procedure NavNextStyle;
    procedure DrawNavButton(const R: TRect; Right: Boolean;
      Hot, Pressed: Boolean);
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState;
      X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState;
      X, Y: Integer); override;
    procedure MouseEnter; override;
    procedure MouseLeave; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;

    procedure UpdateStereo(const StereoBands: array of TTuneSpectrum;
      const Levels: TTuneStereoLevels;
      const StereoPCM: TTuneStereoWindow); overload;
    procedure UpdateStereo(const StereoBands: array of TTuneSpectrum;
      const Levels: TTuneStereoLevels); overload;

    procedure UpdateBands(const NewBands: array of Single);
    procedure UpdateSamples(const Samples: TTuneStereoWindow; SampleRate: Integer);

    procedure Reset;

    property Band[Index: Integer]: Single read GetBand;
    property Peak[Index: Integer]: Single read GetPeak;
    property StereoBand[Channel, Index: Integer]: Single read GetStereoBand;

    property Style: TZXSpectrumStyle read FStyle write SetStyle;
    property BarColor: TBGRAPixel read FBarColor write SetBarColor;
    property BarColorHi: TBGRAPixel read FBarColorHi write SetBarColorHi;
    property BackgroundColor: TBGRAPixel read FBackgroundColor write SetBackgroundColor;
    property GridColor: TBGRAPixel read FGridColor write SetGridColor;
    property PeakColor: TBGRAPixel read FPeakColor write SetPeakColor;
  published
    property ShowGrid: Boolean read FShowGrid write SetShowGrid default True;
    property ShowPeaks: Boolean read FShowPeaks write SetShowPeaks default True;
    property Attack: Single read FAttack write FAttack;
    property Release: Single read FRelease write FRelease;
    property PeakHoldFrames: Integer read FPeakHoldFrames write FPeakHoldFrames default 12;
    property BarGap: Integer read FBarGap write FBarGap default 1;
    property BarRadius: Integer read FBarRadius write FBarRadius default 2;
    property SampleRate: Integer read FSampleRate write FSampleRate default 44100;
    property NavButtonSize: Integer read FNavSize write FNavSize default 18;
    property NavButtonMargin: Integer read FNavMargin write FNavMargin default 6;
    property PopupMenu;
    property OnClick;
    property OnContextPopup;
  end;

procedure Register;

implementation

procedure Register;
begin
  RegisterComponents('ZXTune', [TZXSpectrumView]);
end;

{ TZXSpectrumView }

constructor TZXSpectrumView.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FStyle := ssBars;

  FBarColor        := BGRA(22, 131, 216, 255);
  FBarColorHi      := BGRA(66, 165, 245, 255);
  FBackgroundColor := BGRA(14, 23, 42, 255);
  FGridColor       := BGRA($90, $90, $90, $20);
  FPeakColor       := BGRA(255, 220, 100, 255);
  FLeftColor       := BGRA(83, 173, 255, 255);
  FRightColor      := BGRA(60, 206, 176, 255);
  FClipColor       := BGRA(255, 112, 133, 255);

  FShowGrid := True;
  FShowPeaks := True;
  FAttack := 0.65;
  FRelease := 0.18;
  FPeakHoldFrames := 12;
  FBarGap := 1;
  FBarRadius := 2;
  FSampleRate := 44100;

  FHistoryRows := 96;
  SetLength(FHistory, TuneSpectrumBands, FHistoryRows);
  FHistoryHead := 0;
  FHistoryValid := False;

  FNavSize := 18;
  FNavMargin := 6;
  FNavVisible := False;
  FHotNavPrev := False;
  FHotNavNext := False;
  FNavPressed := -1;

  Width := 200;
  Height := 80;
end;

destructor TZXSpectrumView.Destroy;
begin
  inherited Destroy;
end;

procedure TZXSpectrumView.Reset;
var
  I, J: Integer;
begin
  FBands := Default(TTuneSpectrum);
  FStereoBands[0] := Default(TTuneSpectrum);
  FStereoBands[1] := Default(TTuneSpectrum);
  FStereoPCM := Default(TTuneStereoWindow);
  FLevels := Default(TTuneStereoLevels);
  FPeaks := Default(TTuneSpectrum);
  for I := 0 to TuneSpectrumBands - 1 do
    FPeakHold[I] := 0;
  for I := 0 to TuneSpectrumBands - 1 do
    for J := 0 to FHistoryRows - 1 do
      FHistory[I, J] := RetroHistoryBg;
  FHistoryHead := 0;
  FHistoryValid := False;
  Invalidate;
end;

procedure TZXSpectrumView.SetStyle(Value: TZXSpectrumStyle);
begin
  if FStyle <> Value then begin FStyle := Value; Invalidate; end;
end;

procedure TZXSpectrumView.SetBarColor(const Value: TBGRAPixel);
begin FBarColor := Value; Invalidate; end;

procedure TZXSpectrumView.SetBarColorHi(const Value: TBGRAPixel);
begin FBarColorHi := Value; Invalidate; end;

procedure TZXSpectrumView.SetBackgroundColor(const Value: TBGRAPixel);
begin FBackgroundColor := Value; Invalidate; end;

procedure TZXSpectrumView.SetGridColor(const Value: TBGRAPixel);
begin FGridColor := Value; Invalidate; end;

procedure TZXSpectrumView.SetPeakColor(const Value: TBGRAPixel);
begin FPeakColor := Value; Invalidate; end;

procedure TZXSpectrumView.SetShowGrid(Value: Boolean);
begin if FShowGrid <> Value then begin FShowGrid := Value; Invalidate; end; end;

procedure TZXSpectrumView.SetShowPeaks(Value: Boolean);
begin if FShowPeaks <> Value then begin FShowPeaks := Value; Invalidate; end; end;

function TZXSpectrumView.GetBand(Index: Integer): Single;
begin
  if (Index >= 0) and (Index < TuneSpectrumBands) then Result := FBands[Index] else Result := 0;
end;

function TZXSpectrumView.GetPeak(Index: Integer): Single;
begin
  if (Index >= 0) and (Index < TuneSpectrumBands) then Result := FPeaks[Index] else Result := 0;
end;

function TZXSpectrumView.GetStereoBand(Channel, Index: Integer): Single;
begin
  if (Channel in [0, 1]) and (Index >= 0) and (Index < TuneSpectrumBands) then
    Result := FStereoBands[Channel][Index]
  else
    Result := 0;
end;

procedure TZXSpectrumView.SmoothBands(const Target: TTuneSpectrum; var Bands: TTuneSpectrum);
var
  I: Integer;
begin
  for I := 0 to TuneSpectrumBands - 1 do
    if Target[I] > Bands[I] then
      Bands[I] := Bands[I] + (Target[I] - Bands[I]) * FAttack
    else
      Bands[I] := Bands[I] + (Target[I] - Bands[I]) * FRelease;
end;

procedure TZXSpectrumView.UpdatePeaks;
var
  I: Integer;
begin
  for I := 0 to TuneSpectrumBands - 1 do
  begin
    if FBands[I] >= FPeaks[I] then
    begin
      FPeaks[I] := FBands[I];
      FPeakHold[I] := FPeakHoldFrames;
    end
    else if FPeakHold[I] > 0 then
      Dec(FPeakHold[I])
    else
      FPeaks[I] := Max(FBands[I], FPeaks[I] - 0.015);
  end;
end;

function TZXSpectrumView.HistoryColor(Value: Single): TBGRAPixel;
var
  T: Single;
begin
  if Value < 0.25 then
    Result := BGRA(
      Round(14 + Value * 4 * 10),
      Round(23 + Value * 4 * 99),
      Round(42 + Value * 4 * 168), $FF)
  else if Value < 0.5 then
  begin
    T := (Value - 0.25) * 4;
    Result := BGRA(Round(24 + T * 24), Round(122 + T * 84), Round(210 + T * 25), $FF);
  end
  else if Value < 0.75 then
  begin
    T := (Value - 0.5) * 4;
    Result := BGRA(Round(48 + T * 207), Round(206 - T * 10), Round(235 - T * 143), $FF);
  end
  else
  begin
    T := (Value - 0.75) * 4;
    Result := BGRA(255, Round(196 - T * 84), Round(92 + T * 41), $FF);
  end;
end;

procedure TZXSpectrumView.PushHistory;
var
  I: Integer;
begin
  for I := 0 to TuneSpectrumBands - 1 do
    FHistory[I, FHistoryHead] := HistoryColor(FBands[I]);
  FHistoryHead := (FHistoryHead + 1) mod FHistoryRows;
  FHistoryValid := True;
end;

procedure TZXSpectrumView.UpdateStereo(const StereoBands: array of TTuneSpectrum;
  const Levels: TTuneStereoLevels; const StereoPCM: TTuneStereoWindow);
begin
  FStereoPCM := StereoPCM;
  UpdateStereo(StereoBands, Levels);
end;

procedure TZXSpectrumView.UpdateStereo(const StereoBands: array of TTuneSpectrum;
  const Levels: TTuneStereoLevels);
var
  Channel, I, N: Integer;
  Target, MonoTarget: TTuneSpectrum;
begin
  N := Length(StereoBands);
  if N < 2 then Exit;

  for Channel := 0 to 1 do
  begin
    Target := Default(TTuneSpectrum);
    for I := 0 to TuneSpectrumBands - 1 do
      Target[I] := EnsureRange(StereoBands[Channel][I], 0, 1);
    SmoothBands(Target, FStereoBands[Channel]);
  end;
  FLevels := Levels;

  MonoTarget := Default(TTuneSpectrum);
  for I := 0 to TuneSpectrumBands - 1 do
    MonoTarget[I] := (FStereoBands[0][I] + FStereoBands[1][I]) * 0.5;
  SmoothBands(MonoTarget, FBands);

  UpdatePeaks;
  PushHistory;
  Invalidate;
end;

procedure TZXSpectrumView.UpdateBands(const NewBands: array of Single);
var
  Target: TTuneSpectrum;
  I, N: Integer;
begin
  N := Length(NewBands);
  if N = 0 then Exit;
  if N > TuneSpectrumBands then N := TuneSpectrumBands;

  Target := Default(TTuneSpectrum);
  for I := 0 to N - 1 do
    Target[I] := EnsureRange(NewBands[I], 0, 1);

  SmoothBands(Target, FBands);
  FStereoBands[0] := FBands;
  FStereoBands[1] := FBands;

  FLevels := Default(TTuneStereoLevels);
  for I := 0 to TuneSpectrumBands - 1 do
  begin
    FLevels.RMS[0] := Max(FLevels.RMS[0], FBands[I]);
    FLevels.RMS[1] := FLevels.RMS[0];
    FLevels.Peak[0] := Max(FLevels.Peak[0], FBands[I]);
    FLevels.Peak[1] := FLevels.Peak[0];
  end;
  FLevels.Correlation := 1.0;

  UpdatePeaks;
  PushHistory;
  Invalidate;
end;

procedure TZXSpectrumView.UpdateSamples(const Samples: TTuneStereoWindow; SampleRate: Integer);
var
  StereoTarget: array[0..1] of TTuneSpectrum;
  Target: TTuneSpectrum;
  I: Integer;
begin
  if SampleRate <= 0 then Exit;
  FSampleRate := SampleRate;
  FStereoPCM := Samples;
  AnalyzeStereo(FStereoPCM, FLevels);

  AnalyzeSpectrum(FStereoPCM.Left,  SampleRate, StereoTarget[0]);
  AnalyzeSpectrum(FStereoPCM.Right, SampleRate, StereoTarget[1]);
  for I := 0 to TuneSpectrumBands - 1 do
    Target[I] := (StereoTarget[0][I] + StereoTarget[1][I]) * 0.5;

  SmoothBands(StereoTarget[0], FStereoBands[0]);
  SmoothBands(StereoTarget[1], FStereoBands[1]);
  SmoothBands(Target, FBands);

  UpdatePeaks;
  PushHistory;
  Invalidate;
end;

procedure TZXSpectrumView.Resize;
begin
  inherited Resize;
  Invalidate;
end;

{ --- Навигационные кнопки --- }

function TZXSpectrumView.NavPrevRect: TRect;
begin
  Result := Rect(
    ClientWidth - FNavMargin - FNavSize * 2 - 4,
    FNavMargin,
    ClientWidth - FNavMargin - FNavSize - 4,
    FNavMargin + FNavSize);
end;

function TZXSpectrumView.NavNextRect: TRect;
begin
  Result := Rect(
    ClientWidth - FNavMargin - FNavSize,
    FNavMargin,
    ClientWidth - FNavMargin,
    FNavMargin + FNavSize);
end;

function TZXSpectrumView.NavButtonAt(X, Y: Integer): Integer;
var
  R: TRect;
begin
  R := NavPrevRect;
  if (X >= R.Left) and (X < R.Right) and (Y >= R.Top) and (Y < R.Bottom) then
    Exit(0);
  R := NavNextRect;
  if (X >= R.Left) and (X < R.Right) and (Y >= R.Top) and (Y < R.Bottom) then
    Exit(1);
  Result := -1;
end;

procedure TZXSpectrumView.NavPrevStyle;
var
  V: Integer;
begin
  V := Ord(FStyle);
  if V > Ord(Low(TZXSpectrumStyle)) then
    Style := TZXSpectrumStyle(V - 1)
  else
    Style := High(TZXSpectrumStyle);
end;

procedure TZXSpectrumView.NavNextStyle;
var
  V: Integer;
begin
  V := Ord(FStyle);
  if V < Ord(High(TZXSpectrumStyle)) then
    Style := TZXSpectrumStyle(V + 1)
  else
    Style := Low(TZXSpectrumStyle);
end;

procedure TZXSpectrumView.DrawNavButton(const R: TRect; Right: Boolean;
  Hot, Pressed: Boolean);
var
  CX, CY, Rad, S: Single;
  BgCol, GlyphCol: TBGRAPixel;
  Pts: array[0..2] of TPointF;
begin
  CX := (R.Left + R.Right) / 2;
  CY := (R.Top + R.Bottom) / 2;
  Rad := R.Width / 2;

  if Pressed or Hot then
  begin
    BgCol := BGRA(66, 165, 245, 255);
    GlyphCol := BGRA(255, 255, 255, 255);
  end
  else
  begin
    BgCol := BGRA(255, 255, 255, 30);
    GlyphCol := BGRA(210, 220, 235, 255);
  end;

  Bitmap.FillEllipseAntialias(CX, CY, Rad, Rad, BgCol);

  S := Rad * 0.45;
  if Right then
  begin
    Pts[0] := PointF(CX - S * 0.5, CY - S);
    Pts[1] := PointF(CX + S * 0.5, CY);
    Pts[2] := PointF(CX - S * 0.5, CY + S);
  end
  else
  begin
    Pts[0] := PointF(CX + S * 0.5, CY - S);
    Pts[1] := PointF(CX - S * 0.5, CY);
    Pts[2] := PointF(CX + S * 0.5, CY + S);
  end;
  Bitmap.FillPolyAntialias(Pts, GlyphCol);
end;

{ --- Мышь --- }

procedure TZXSpectrumView.MouseDown(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  Nav: Integer;
begin
  inherited MouseDown(Button, Shift, X, Y);

  if Button = mbLeft then
  begin
    Nav := NavButtonAt(X, Y);
    if Nav >= 0 then
    begin
      FNavPressed := Nav;
      Invalidate;
      Exit;
    end;
  end;

  if (Button = mbRight) and (PopupMenu <> nil) then
    PopupMenu.Popup(Self.ClientToScreen(Point(X, Y)).X,
                    Self.ClientToScreen(Point(X, Y)).Y);
end;

procedure TZXSpectrumView.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  Nav: Integer;
  H1, H2: Boolean;
begin
  inherited MouseMove(Shift, X, Y);
  Nav := NavButtonAt(X, Y);
  H1 := Nav = 0;
  H2 := Nav = 1;
  if (H1 <> FHotNavPrev) or (H2 <> FHotNavNext) then
  begin
    FHotNavPrev := H1;
    FHotNavNext := H2;
    if H1 or H2 then Screen.Cursor := crHandPoint
    else Screen.Cursor := crDefault;
    Invalidate;
  end;
end;

procedure TZXSpectrumView.MouseUp(Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
var
  Nav: Integer;
begin
  inherited MouseUp(Button, Shift, X, Y);
  if FNavPressed >= 0 then
  begin
    Nav := NavButtonAt(X, Y);
    if (FNavPressed = 0) and (Nav = 0) then NavPrevStyle
    else if (FNavPressed = 1) and (Nav = 1) then NavNextStyle;
    FNavPressed := -1;
    Invalidate;
  end;
end;

procedure TZXSpectrumView.MouseEnter;
begin
  inherited MouseEnter;
  FNavVisible := True;
  Invalidate;
end;

procedure TZXSpectrumView.MouseLeave;
begin
  inherited MouseLeave;
  FNavVisible := False;
  FHotNavPrev := False;
  FHotNavNext := False;
  FNavPressed := -1;
  Screen.Cursor := crDefault;
  Invalidate;
end;

{ --- Отрисовка --- }

procedure TZXSpectrumView.Paint;
var
  W, H: Single;
begin
  inherited Paint;

  W := Bitmap.Width;
  H := Bitmap.Height;
  if (W <= 0) or (H <= 0) then Exit;

  DrawBackground;
  DrawGrid(Bitmap.Width, Bitmap.Height);

  case FStyle of
    ssBars:        RenderBars(W, H, FBands, False);
    ssBarsPeak:    RenderBars(W, H, FBands, True);
    ssArea:        RenderArea(W, H);
    ssSpectrogram: RenderSpectrogram(W, H);
    ssMirror:      RenderMirror(W, H);
    ssRadial:      RenderRadial(W, H);
    ssLED:         RenderLED(W, H);
    ssStereoBars:  RenderStereoBars(W, H);
    ssStereoCurve: RenderStereoCurve(W, H);
    ssGoniometer:  RenderGoniometer(W, H);
    ssVUMeters:    RenderVUMeters(W, H);
  end;

  { Кнопки < > — только при наведении на контрол }
  //..
  if FNavVisible then
  begin
    DrawNavButton(NavPrevRect, False, FHotNavPrev, FNavPressed = 0);
    DrawNavButton(NavNextRect, True,  FHotNavNext, FNavPressed = 1);
  end;

  Bitmap.Draw(Canvas, 0, 0, True);
end;

procedure TZXSpectrumView.DrawBackground;
begin
  Bitmap.FillRect(0, 0, Bitmap.Width, Bitmap.Height, BackgroundColor, dmSet);
end;

procedure TZXSpectrumView.DrawGrid(W, H: Integer);
var
  I, Y: Integer;
begin
  if not FShowGrid then Exit;
  if not (FStyle in [ssBars, ssArea, ssBarsPeak, ssMirror, ssStereoCurve]) then Exit;
  for I := 1 to 4 do
  begin
    Y := Round(H * I / 4);
    Bitmap.DrawLine(0, Y, W, Y, FGridColor, True);
  end;
end;

procedure TZXSpectrumView.RenderBars(W, H: Single; const Bands: TTuneSpectrum;
  WithPeaks: Boolean);
var
  I: Integer;
  X, Y, Step, V: Single;
  BarColor_, PeakColor_: TBGRAPixel;
  Rad: Single;
begin
  BarColor_  := BGRA($16, $83, $D8, $FF);
  PeakColor_ := BGRA($64, $D8, $EB, $FF);

  Rad := FBarRadius;
  if Rad < 0 then Rad := 0;

  Step := W / TuneSpectrumBands;

  for I := 0 to TuneSpectrumBands - 1 do
  begin
    X := I * Step;
    V := EnsureRange(Bands[I], 0, 1);
    Y := H - Max(2.0, V * (H - 4));

    Bitmap.FillRoundRectAntialias(
      Round(X + Step * 0.1), Round(Y),
      Round(X + Step * 0.9), Round(H),
      Rad, Rad, BarColor_);

    if WithPeaks and FShowPeaks and (FPeaks[I] > 0.005) then
    begin
      Y := Max(0.0, H - FPeaks[I] * (H - 4) - 2);
      Bitmap.FillRect(
        Round(X + Step * 0.1), Round(Y),
        Round(X + Step * 0.9), Round(Y + 2),
        PeakColor_, dmSet);
    end;
  end;
end;

procedure TZXSpectrumView.RenderArea(W, H: Single);
var
  I, X, Y, X2, Y2: Integer;
  Pts: array of TPointF;
  FillColor, LineColor: TBGRAPixel;
begin
  Pts := nil;
  SetLength(Pts, TuneSpectrumBands + 2);
  Pts[0] := PointF(0, H);
  for I := 0 to TuneSpectrumBands - 1 do
  begin
    X := Round(I * W / (TuneSpectrumBands - 1));
    Y := Round(H - Max(2.0, FBands[I] * (H - 4)));
    Pts[I + 1] := PointF(X, Y);
  end;
  Pts[TuneSpectrumBands + 1] := PointF(W, H);

  FillColor := BGRA($16, $83, $D8, 48);
  Bitmap.FillPolyAntialias(Pts, FillColor);

  LineColor := BGRA($16, $83, $D8, $FF);
  for I := 0 to TuneSpectrumBands - 2 do
  begin
    X  := Round(I * W / (TuneSpectrumBands - 1));
    Y  := Round(H - Max(2.0, FBands[I] * (H - 4)));
    X2 := Round((I + 1) * W / (TuneSpectrumBands - 1));
    Y2 := Round(H - Max(2.0, FBands[I + 1] * (H - 4)));
    Bitmap.DrawLineAntialias(X, Y, X2, Y2, LineColor, 2);
  end;
end;

procedure TZXSpectrumView.RenderSpectrogram(W, H: Single);
var
  I, Row, SrcRow: Integer;
  X0, X1, Y0, Y1: Single;
begin
  if not FHistoryValid then Exit;
  for Row := 0 to FHistoryRows - 1 do
  begin
    SrcRow := (FHistoryHead - 1 - Row + FHistoryRows) mod FHistoryRows;
    Y0 := Row * H / FHistoryRows;
    Y1 := (Row + 1) * H / FHistoryRows;
    X0 := 0;
    for I := 0 to TuneSpectrumBands - 1 do
    begin
      X1 := (I + 1) * W / TuneSpectrumBands;
      Bitmap.FillRect(Round(X0), Round(Y0), Round(X1), Round(Y1),
        FHistory[I, SrcRow], dmSet);
      X0 := X1;
    end;
  end;
end;

procedure TZXSpectrumView.RenderMirror(W, H: Single);
var
  I: Integer;
  X, Step, Level: Single;
  TopColor, BottomColor, SepColor: TBGRAPixel;
begin
  TopColor    := BGRA($16, $83, $D8, $FF);
  BottomColor := BGRA($3C, $CE, $B0, $B2);
  SepColor    := BGRA($88, $CD, $EE, $60);

  Bitmap.DrawLine(0, Round(H / 2), Round(W), Round(H / 2), SepColor, True);

  Step := W / TuneSpectrumBands;
  for I := 0 to TuneSpectrumBands - 1 do
  begin
    X := I * Step;
    Level := EnsureRange(FBands[I], 0, 1) * Max(0.0, H / 2 - 2);

    Bitmap.FillRect(
      Round(X + Step * 0.1), Round(H / 2 - Level),
      Round(X + Step * 0.9), Round(H / 2),
      TopColor, dmDrawWithTransparency);

    Bitmap.FillRect(
      Round(X + Step * 0.1), Round(H / 2),
      Round(X + Step * 0.9), Round(H / 2 + Level),
      BottomColor, dmDrawWithTransparency);
  end;
end;

procedure TZXSpectrumView.RenderRadial(W, H: Single);
var
  I: Integer;
  CX, CY, Radius, Reach, Angle, Level, EX, EY, PenW: Single;
  LineColor: TBGRAPixel;
begin
  CX := W / 2;
  CY := H / 2;
  Radius := Min(W, H) * 0.18;
  Reach := Min(W, H) * 0.46 - Radius;

  Bitmap.EllipseAntialias(CX, CY, Radius, Radius, BGRA($16, $83, $D8, 48), 1);

  PenW := Max(1.0, Min(4.0, Radius * 0.09));

  for I := 0 to TuneSpectrumBands - 1 do
  begin
    Angle := -Pi / 2 + I * 2 * Pi / TuneSpectrumBands;
    Level := EnsureRange(FBands[I], 0, 1);

    LineColor := BGRA($16, $83, $D8, Round((0.4 + Level * 0.6) * 255));

    Bitmap.DrawLineAntialias(
      CX + Cos(Angle) * Radius, CY + Sin(Angle) * Radius,
      CX + Cos(Angle) * (Radius + Max(1.0, Level * Reach)),
      CY + Sin(Angle) * (Radius + Max(1.0, Level * Reach)),
      LineColor, PenW);

    if FPeaks[I] > 0.005 then
    begin
      EX := CX + Cos(Angle) * (Radius + FPeaks[I] * Reach);
      EY := CY + Sin(Angle) * (Radius + FPeaks[I] * Reach);
      Bitmap.FillEllipseAntialias(EX, EY, 1, 1, BGRA($64, $D8, $EB, $FF));
    end;
  end;
end;

procedure TZXSpectrumView.RenderLED(W, H: Single);
const
  Segments = 24;
var
  I, Segment: Integer;
  Cols, Wi: Integer;
  GapPx: Integer;
  BaseW, RemW: Integer;
  XLeft, XRight: Integer;
  Level: Single;
  BaseH, RemH: Integer;
  Y_, SegTop, SegBot: Integer;
  CellColor: TBGRAPixel;
  LedGreen, LedYellow, LedRed, LedOff: TBGRAPixel;

  function ColLeft(AIndex: Integer): Integer;
  begin
    if AIndex < RemW then
      Result := AIndex * (BaseW + 1)
    else
      Result := RemW * (BaseW + 1) + (AIndex - RemW) * BaseW;
  end;

begin
  LedGreen  := BGRA($3C, $CE, $B0, $FF);
  LedYellow := BGRA($FF, $C4, $5C, $FF);
  LedRed    := BGRA($FF, $70, $85, $FF);
  LedOff    := BGRA($16, $83, $D8, $18);

  Cols := TuneSpectrumBands div 2;

  GapPx := 2;

  Wi := Round(W) - GapPx * (Cols - 1);
  if Wi < Cols then
  begin
    Wi := Cols;
    GapPx := 0;
  end;
  BaseW := Wi div Cols;
  RemW  := Wi mod Cols;

  BaseH := (Round(H) - GapPx * (Segments - 1)) div Segments;
  RemH  := (Round(H) - GapPx * (Segments - 1)) mod Segments;
  if BaseH < 1 then
  begin
    BaseH := 1;
    GapPx := 0;
    RemH  := 0;
  end;

  for I := 0 to Cols - 1 do
  begin
    Level := Max(FBands[I * 2], FBands[I * 2 + 1]);

    XLeft  := ColLeft(I) + I * GapPx;
    if I < RemW then
      XRight := XLeft + (BaseW + 1)
    else
      XRight := XLeft + BaseW;

    Y_ := Round(H);
    for Segment := 0 to Segments - 1 do
    begin
      if Segment < RemH then
        SegTop := Y_ - (BaseH + 1)
      else
        SegTop := Y_ - BaseH;
      SegBot := Y_;

      if (Segment + 1) / Segments > Level then
        CellColor := LedOff
      else if Segment >= Segments - 3 then
        CellColor := LedRed
      else if Segment >= Segments - 7 then
        CellColor := LedYellow
      else
        CellColor := LedGreen;

      Bitmap.FillRect(XLeft, SegTop, XRight, SegBot, CellColor, dmSet);

      if Segment < RemH then
        Dec(Y_, BaseH + 1 + GapPx)
      else
        Dec(Y_, BaseH + GapPx);
    end;
  end;
end;

procedure TZXSpectrumView.RenderStereoBars(W, H: Single);
var
  Channel, I: Integer;
  Step, X, Level, Y: Single;
  LabelRect: TRect;
  SepColor: TBGRAPixel;
begin
  Step := W / TuneSpectrumBands;
  for Channel := 0 to 1 do
  begin
    for I := 0 to TuneSpectrumBands - 1 do
    begin
      X := I * Step;
      Level := FStereoBands[Channel][I] * Max(0.0, H / 2 - 14);
      Y := (Channel + 1) * H / 2;
      if Channel = 0 then
        Bitmap.FillRect(
          Round(X + Step * 0.1), Round(Y - Level),
          Round(X + Step * 0.9), Round(Y), FLeftColor, dmSet)
      else
        Bitmap.FillRect(
          Round(X + Step * 0.1), Round(Y - Level),
          Round(X + Step * 0.9), Round(Y), FRightColor, dmSet);
    end;
  end;

  SepColor := BGRA($88, $CD, $EE, $40);
  Bitmap.DrawLine(0, Round(H / 2), Round(W), Round(H / 2), SepColor, True);

  Bitmap.FontName := 'default';
  Bitmap.FontHeight := -11;
  Bitmap.FontStyle := [];
  LabelRect := Rect(4, 0, 120, 16);
  Bitmap.TextRect(LabelRect, 'L · левый', taLeftJustify, tlCenter, FLeftColor);
  LabelRect := Rect(4, Round(H / 2), 120, Round(H / 2) + 16);
  Bitmap.TextRect(LabelRect, 'R · правый', taLeftJustify, tlCenter, FRightColor);
end;

procedure TZXSpectrumView.RenderStereoCurve(W, H: Single);
var
  Channel, I, X, Y, X2, Y2: Integer;
begin
  for Channel := 0 to 1 do
  begin
    for I := 0 to TuneSpectrumBands - 2 do
    begin
      X  := Round(I * W / (TuneSpectrumBands - 1));
      Y  := Round(H - FStereoBands[Channel][I] * Max(0.0, H - 18) - 2);
      X2 := Round((I + 1) * W / (TuneSpectrumBands - 1));
      Y2 := Round(H - FStereoBands[Channel][I + 1] * Max(0.0, H - 18) - 2);
      if Channel = 0 then
        Bitmap.DrawLineAntialias(X, Y, X2, Y2, FLeftColor, 2)
      else
        Bitmap.DrawLineAntialias(X, Y, X2, Y2, FRightColor, 2);
    end;
  end;

  Bitmap.FontName := 'default';
  Bitmap.FontHeight := -11;
  Bitmap.FontStyle := [];
  Bitmap.TextRect(Rect(4, 0, 110, 16),
    'L · левый', taLeftJustify, tlCenter, FLeftColor);
  Bitmap.TextRect(Rect(110, 0, 220, 16),
    'R · правый', taLeftJustify, tlCenter, FRightColor);
end;

procedure TZXSpectrumView.RenderGoniometer(W, H: Single);
var
  CX, CY, Radius, Reach, Gain, X, Y, Mid, Side, Corr, MarkerX: Single;
  I: Integer;
  Pts: array of TPointF;
  LabelRect: TRect;
  GridColor_: TBGRAPixel;
begin
  GridColor_ := BGRA($88, $CD, $EE, $40);

  CX := W * 0.3;
  CY := H / 2;
  Radius := Min(W * 0.27, H * 0.43);

  Bitmap.EllipseAntialias(CX, CY, Radius, Radius, GridColor_, 1);

  Bitmap.DrawLine(Round(CX - Radius), Round(CY), Round(CX + Radius), Round(CY),
    GridColor_, True);
  Bitmap.DrawLine(Round(CX), Round(CY - Radius), Round(CX), Round(CY + Radius),
    GridColor_, True);

  Gain := Max(FLevels.Peak[0], FLevels.Peak[1]);
  if Gain > 0.000001 then
    Gain := Radius / Gain
  else
    Gain := 0;

  Pts := nil;
  SetLength(Pts, TuneFFTSize);
  for I := 0 to TuneFFTSize - 1 do
  begin
    Mid := (FStereoPCM.Left[I] + FStereoPCM.Right[I]) * 0.5;
    Side := (FStereoPCM.Right[I] - FStereoPCM.Left[I]) * 0.5;
    Pts[I] := PointF(CX + Side * Gain, CY - Mid * Gain);
  end;
  Bitmap.DrawPolyLineAntialias(Pts, FRightColor, 1);

  X := W * 0.58;
  Reach := W * 0.39;
  Y := H * 0.4;
  Corr := EnsureRange(FLevels.Correlation, -1.0, 1.0);

  LabelRect := Rect(Round(X), 0, Round(W), Round(H * 0.25));
  Bitmap.FontName := 'default';
  Bitmap.FontHeight := -12;
  Bitmap.FontStyle := [];
  Bitmap.TextRect(LabelRect, Format('Корреляция: %.2f', [Corr]),
    taLeftJustify, tlCenter, RetroText);

  Bitmap.DrawLine(Round(X), Round(Y), Round(X + Reach), Round(Y),
    GridColor_, True);

  MarkerX := X + (Corr + 1) * 0.5 * Reach;
  Bitmap.FillEllipseAntialias(MarkerX, Y, 3, 3, FRightColor);

  Bitmap.FontHeight := -11;
  Bitmap.FontStyle := [];
  Bitmap.TextRect(
    Rect(Round(X), Round(H * 0.45), Round(X + 20), Round(H * 0.65)),
    '-1', taLeftJustify, tlCenter, RetroTextDim);
  Bitmap.TextRect(
    Rect(Round(X + Reach * 0.5 - 10), Round(H * 0.45),
         Round(X + Reach * 0.5 + 10), Round(H * 0.65)),
    '0', taCenter, tlCenter, RetroTextDim);
  Bitmap.TextRect(
    Rect(Round(X + Reach - 20), Round(H * 0.45),
         Round(X + Reach), Round(H * 0.65)),
    '+1', taRightJustify, tlCenter, RetroTextDim);

  Bitmap.TextRect(
    Rect(Round(X), Round(H * 0.68), Round(W), Round(H)),
    'Моно ↑  ·  противофаза ↔', taLeftJustify, tlCenter, RetroTextDim);
end;

procedure TZXSpectrumView.RenderVUMeters(W, H: Single);
var
  Channel: Integer;
  X, Reach, Y, Level: Single;
  LabelRect: TRect;
  Text_: string;
  S: string;
  PeakColor_: TBGRAPixel;

  function MeterLevel(Value: Single): Single;
  begin
    Result := EnsureRange((20 * Log10(Max(Value, 0.000001)) + 60) / 60, 0.0, 1.0);
  end;

  function RMSdB(Value: Single): Single;
  begin
    Result := 20 * Log10(Max(Value, 0.000001));
  end;

begin
  PeakColor_ := BGRA($FF, $C4, $5C, $FF);

  Bitmap.FontName := 'default';
  Bitmap.FontHeight := -11;
  Bitmap.FontStyle := [];

  for Channel := 0 to 1 do
  begin
    X := W * 0.05;
    Reach := W * 0.9;
    Y := Channel * H / 2 + H * 0.22;

    Bitmap.FillRect(Round(X), Round(Y), Round(X + Reach), Round(Y + H * 0.16),
      BGRA($16, $83, $D8, $20), dmSet);

    if Channel = 0 then
      Bitmap.FillRect(Round(X), Round(Y),
        Round(X + Reach * MeterLevel(FLevels.RMS[Channel])),
        Round(Y + H * 0.16), FLeftColor, dmSet)
    else
      Bitmap.FillRect(Round(X), Round(Y),
        Round(X + Reach * MeterLevel(FLevels.RMS[Channel])),
        Round(Y + H * 0.16), FRightColor, dmSet);

    Level := X + Reach * MeterLevel(FLevels.Peak[Channel]);
    Bitmap.DrawLineAntialias(Level, Y, Level, Y + H * 0.16, PeakColor_, 2);

    if Channel = 0 then S := 'L' else S := 'R';
    Text_ := Format('%s   RMS %.1f dBFS   ·   пик %.1f dBFS',
      [S, RMSdB(FLevels.RMS[Channel]), RMSdB(FLevels.Peak[Channel])]);

    LabelRect := Rect(Round(X), Round(Channel * H / 2), Round(W), Round(Y));
    if Channel = 0 then
      Bitmap.TextRect(LabelRect, Text_, taLeftJustify, tlCenter, FLeftColor)
    else
      Bitmap.TextRect(LabelRect, Text_, taLeftJustify, tlCenter, FRightColor);
  end;
end;

initialization
  RetroAccent     := BGRA($16, $83, $D8, $FF);
  RetroAccentSoft := BGRA($16, $83, $D8, $20);
  RetroLeft       := BGRA($53, $AD, $FF, $FF);
  RetroRight      := BGRA($3C, $CE, $B0, $FF);
  RetroPeak       := BGRA($FF, $C4, $5C, $FF);
  RetroClip       := BGRA($FF, $70, $85, $FF);
  RetroGrid       := BGRA($90, $90, $90, $20);
  RetroText       := BGRA($D6, $E5, $F5, $FF);
  RetroTextDim    := BGRA($88, $A5, $BD, $FF);
  RetroHistoryBg  := BGRA($0E, $17, $2A, $FF);

end.
