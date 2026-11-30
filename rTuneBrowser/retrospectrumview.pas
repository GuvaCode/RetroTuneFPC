unit RetroSpectrumView;

{$mode Delphi}{$H+}

interface

uses
  Classes, SysUtils, Math,
  raylib, raymath,
  RetroTune.Spectrum;

type
  TRetroSpectrumStyle = (
    ssBars, ssBarsPeak, ssMirror,
    ssStereoBars, ssStereoCurve, ssVUMeters
  );

type
  { TRetroSpectrumView }
  TRetroSpectrumView = class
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

    FStyle: TRetroSpectrumStyle;
    FShowGrid: Boolean;
    FShowPeaks: Boolean;
    FBarRadius: Single;

    FSampleRate: Integer;

    // Цвета (Raylib TColor)
    FBarColor: TColor;
    FBarColorHi: TColor;
    FBackgroundColor: TColor;
    FGridColor: TColor;
    FPeakColor: TColor;
    FLeftColor: TColor;
    FRightColor: TColor;
    FClipColor: TColor;

    // === БЕЗОПАСНЫЕ КОНСТРУКТОРЫ ДЛЯ СОВМЕСТИМОСТИ ===
    function MakeColor(R, G, B, A: Byte): TColor; inline;
    function MakeVector2(X, Y: Single): TVector2; inline;
    function MakeRectangle(X, Y, W, H: Single): TRectangle; inline;

    procedure SetStyle(Value: TRetroSpectrumStyle);
    procedure SmoothBands(const Target: TTuneSpectrum; var Bands: TTuneSpectrum);
    procedure UpdatePeaks;

    // Методы отрисовки
    procedure DrawGrid(X, Y, W, H: Single);
    procedure RenderBars(X, Y, W, H: Single; const Bands: TTuneSpectrum; WithPeaks: Boolean);

    procedure RenderMirror(X, Y, W, H: Single);
    procedure RenderStereoBars(X, Y, W, H: Single);
    procedure RenderStereoCurve(X, Y, W, H: Single);
    procedure RenderVUMeters(X, Y, W, H: Single);

  public
    constructor Create;
    destructor Destroy; override;

    procedure UpdateSamples(const Samples: TTuneStereoWindow; SampleRate: Integer);
    procedure Draw(Bounds: TRectangle);
    procedure Reset;

    property Style: TRetroSpectrumStyle read FStyle write SetStyle;
    property ShowGrid: Boolean read FShowGrid write FShowGrid default True;
    property ShowPeaks: Boolean read FShowPeaks write FShowPeaks default True;
    property Attack: Single read FAttack write FAttack;
    property Release: Single read FRelease write FRelease;
    property PeakHoldFrames: Integer read FPeakHoldFrames write FPeakHoldFrames;
    property BarRadius: Single read FBarRadius write FBarRadius;

    property BarColor: TColor read FBarColor write FBarColor;
    property BarColorHi: TColor read FBarColorHi write FBarColorHi;
    property BackgroundColor: TColor read FBackgroundColor write FBackgroundColor;
    property GridColor: TColor read FGridColor write FGridColor;
    property PeakColor: TColor read FPeakColor write FPeakColor;
    property LeftColor: TColor read FLeftColor write FLeftColor;
    property RightColor: TColor read FRightColor write FRightColor;
  end;

implementation

{ TRetroSpectrumView }

function TRetroSpectrumView.MakeColor(R, G, B, A: Byte): TColor; inline;
begin
  Result.r := R; Result.g := G; Result.b := B; Result.a := A;
end;

function TRetroSpectrumView.MakeVector2(X, Y: Single): TVector2; inline;
begin
  Result.x := X; Result.y := Y;
end;

function TRetroSpectrumView.MakeRectangle(X, Y, W, H: Single): TRectangle; inline;
begin
  Result.x := X; Result.y := Y; Result.width := W; Result.height := H;
end;

constructor TRetroSpectrumView.Create;
begin
  inherited Create;
  FStyle := ssBars;

  FBarColor        := MakeColor(22, 131, 216, 255);
  FBarColorHi      := MakeColor(66, 165, 245, 255);
  FBackgroundColor := MakeColor(14, 23, 42, 200);
  FGridColor       := MakeColor(144, 144, 144, 32);
  FPeakColor       := MakeColor(255, 220, 100, 255);
  FLeftColor       := MakeColor(83, 173, 255, 255);
  FRightColor      := MakeColor(60, 206, 176, 255);
  FClipColor       := MakeColor(255, 112, 133, 255);

  FShowGrid := True;
  FShowPeaks := True;
  FAttack := 0.65;
  FRelease := 0.18;
  FPeakHoldFrames := 12;
  FBarRadius := 0.3;
  FSampleRate := 44100;

  Reset;
end;

destructor TRetroSpectrumView.Destroy;
begin
  inherited Destroy;
end;

procedure TRetroSpectrumView.Reset;
var
  I: Integer;
begin
  FBands := Default(TTuneSpectrum);
  FStereoBands[0] := Default(TTuneSpectrum);
  FStereoBands[1] := Default(TTuneSpectrum);
  FStereoPCM := Default(TTuneStereoWindow);
  FLevels := Default(TTuneStereoLevels);
  FPeaks := Default(TTuneSpectrum);
  for I := 0 to TuneSpectrumBands - 1 do
    FPeakHold[I] := 0;
end;

procedure TRetroSpectrumView.SetStyle(Value: TRetroSpectrumStyle);
begin
  FStyle := Value;
end;

procedure TRetroSpectrumView.SmoothBands(const Target: TTuneSpectrum; var Bands: TTuneSpectrum);
var
  I: Integer;
begin
  for I := 0 to TuneSpectrumBands - 1 do
    if Target[I] > Bands[I] then
      Bands[I] := Bands[I] + (Target[I] - Bands[I]) * FAttack
    else
      Bands[I] := Bands[I] + (Target[I] - Bands[I]) * FRelease;
end;

procedure TRetroSpectrumView.UpdatePeaks;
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

procedure TRetroSpectrumView.UpdateSamples(const Samples: TTuneStereoWindow; SampleRate: Integer);
var
  StereoTarget: array[0..1] of TTuneSpectrum;
  Target: TTuneSpectrum;
  I: Integer;
begin
  if SampleRate <= 0 then Exit;
  FSampleRate := SampleRate;
  FStereoPCM := Samples;

  AnalyzeStereo(FStereoPCM, FLevels);
  AnalyzeSpectrum(FStereoPCM.Left, SampleRate, StereoTarget[0]);
  AnalyzeSpectrum(FStereoPCM.Right, SampleRate, StereoTarget[1]);

  for I := 0 to TuneSpectrumBands - 1 do
    Target[I] := (StereoTarget[0][I] + StereoTarget[1][I]) * 0.5;

  SmoothBands(StereoTarget[0], FStereoBands[0]);
  SmoothBands(StereoTarget[1], FStereoBands[1]);
  SmoothBands(Target, FBands);

  UpdatePeaks;
end;

procedure TRetroSpectrumView.Draw(Bounds: TRectangle);
begin
  DrawRectangleRec(Bounds, FBackgroundColor);

  if FShowGrid and (FStyle in [ssBars, ssBarsPeak, ssMirror, ssStereoCurve]) then
    DrawGrid(Bounds.x, Bounds.y, Bounds.width, Bounds.height);

  case FStyle of
    ssBars:        RenderBars(Bounds.x, Bounds.y, Bounds.width, Bounds.height, FBands, False);
    ssBarsPeak:    RenderBars(Bounds.x, Bounds.y, Bounds.width, Bounds.height, FBands, True);

    ssMirror:      RenderMirror(Bounds.x, Bounds.y, Bounds.width, Bounds.height);
    ssStereoBars:  RenderStereoBars(Bounds.x, Bounds.y, Bounds.width, Bounds.height);
    ssStereoCurve: RenderStereoCurve(Bounds.x, Bounds.y, Bounds.width, Bounds.height);
    ssVUMeters:    RenderVUMeters(Bounds.x, Bounds.y, Bounds.width, Bounds.height);
  end;

  DrawRectangleLinesEx(Bounds, 1, FGridColor);
end;

procedure TRetroSpectrumView.DrawGrid(X, Y, W, H: Single);
var
  I: Integer;
  LineY: Single;
begin
  for I := 1 to 4 do
  begin
    LineY := Y + (H * I / 4);
    DrawLineV(MakeVector2(X, LineY), MakeVector2(X + W, LineY), FGridColor);
  end;
end;

procedure TRetroSpectrumView.RenderBars(X, Y, W, H: Single; const Bands: TTuneSpectrum; WithPeaks: Boolean);
var
  I: Integer;
  Step, BarX, BarW, V, BarH, BarY: Single;
begin
  Step := W / TuneSpectrumBands;
  BarW := Step * 0.8;

  for I := 0 to TuneSpectrumBands - 1 do
  begin
    BarX := X + I * Step + (Step * 0.1);
    V := EnsureRange(Bands[I], 0.0, 1.0);
    BarH := Max(2.0, V * (H - 4));
    BarY := Y + H - BarH;

    DrawRectangleRounded(MakeRectangle(BarX, BarY, BarW, BarH), FBarRadius, 4, FBarColor);

    if WithPeaks and FShowPeaks and (FPeaks[I] > 0.005) then
    begin
      BarY := Y + Max(0.0, H - FPeaks[I] * (H - 4) - 2);
      DrawRectangle(Round(BarX), Round(BarY), Round(BarW), 2, FPeakColor);
    end;
  end;
end;



procedure TRetroSpectrumView.RenderMirror(X, Y, W, H: Single);
var
  I: Integer;
  Step, BarX, BarW, Level, MidY: Single;
begin
  MidY := Y + H / 2;
  DrawLineV(MakeVector2(X, MidY), MakeVector2(X + W, MidY), FGridColor);

  Step := W / TuneSpectrumBands;
  BarW := Step * 0.8;

  for I := 0 to TuneSpectrumBands - 1 do
  begin
    BarX := X + I * Step + (Step * 0.1);
    Level := EnsureRange(FBands[I], 0.0, 1.0) * Max(0.0, H / 2 - 2);

    DrawRectangle(Round(BarX), Round(MidY - Level), Round(BarW), Round(Level), ColorAlpha(FLeftColor, 0.8));
    DrawRectangle(Round(BarX), Round(MidY), Round(BarW), Round(Level), ColorAlpha(FRightColor, 0.6));
  end;
end;

procedure TRetroSpectrumView.RenderStereoBars(X, Y, W, H: Single);
var
  Channel, I: Integer;
  Step, BarX, BarW, Level, BarY: Single;
begin
  Step := W / TuneSpectrumBands;
  BarW := Step * 0.8;

  for Channel := 0 to 1 do
  begin
    for I := 0 to TuneSpectrumBands - 1 do
    begin
      BarX := X + I * Step + (Step * 0.1);
      Level := FStereoBands[Channel][I] * Max(0.0, H / 2 - 14);
      BarY := Y + (Channel + 1) * H / 2;

      if Channel = 0 then
        DrawRectangle(Round(BarX), Round(BarY - Level), Round(BarW), Round(Level), FLeftColor)
      else
        DrawRectangle(Round(BarX), Round(BarY - Level), Round(BarW), Round(Level), FRightColor);
    end;
  end;

  DrawLineV(MakeVector2(X, Y + H / 2), MakeVector2(X + W, Y + H / 2), FGridColor);
end;

procedure TRetroSpectrumView.RenderStereoCurve(X, Y, W, H: Single);
var
  Channel, I: Integer;
  PtsL, PtsR: array of TVector2;
  PtX, PtY: Single;
begin
  SetLength(PtsL, TuneSpectrumBands);
  SetLength(PtsR, TuneSpectrumBands);

  for I := 0 to TuneSpectrumBands - 1 do
  begin
    PtX := X + (I * W / (TuneSpectrumBands - 1));

    PtY := Y + H - FStereoBands[0][I] * Max(0.0, H - 18) - 2;
    PtsL[I] := MakeVector2(PtX, PtY);

    PtY := Y + H - FStereoBands[1][I] * Max(0.0, H - 18) - 2;
    PtsR[I] := MakeVector2(PtX, PtY);
  end;

  DrawLineStrip(@PtsL[0], Length(PtsL), FLeftColor);
  DrawLineStrip(@PtsR[0], Length(PtsR), FRightColor);

  SetLength(PtsL, 0);
  SetLength(PtsR, 0);
end;

procedure TRetroSpectrumView.RenderVUMeters(X, Y, W, H: Single);
var
  Channel: Integer;
  MeterX, Reach, MeterY, Level, PeakX: Single;
  function MeterLevel(Value: Single): Single;
  begin
    Result := EnsureRange((20 * Log10(Max(Value, 0.000001)) + 60) / 60, 0.0, 1.0);
  end;
begin
  for Channel := 0 to 1 do
  begin
    MeterX := X + W * 0.05;
    Reach := W * 0.9;
    MeterY := Y + Channel * H / 2 + H * 0.22;

    DrawRectangle(Round(MeterX), Round(MeterY), Round(Reach), Round(H * 0.16), ColorAlpha(FBarColor, 0.2));

    Level := Reach * MeterLevel(FLevels.RMS[Channel]);
    if Channel = 0 then
      DrawRectangle(Round(MeterX), Round(MeterY), Round(Level), Round(H * 0.16), FLeftColor)
    else
      DrawRectangle(Round(MeterX), Round(MeterY), Round(Level), Round(H * 0.16), FRightColor);

    PeakX := MeterX + Reach * MeterLevel(FLevels.Peak[Channel]);
    DrawLineV(MakeVector2(PeakX, MeterY), MakeVector2(PeakX, MeterY + H * 0.16), FPeakColor);
  end;
end;

end.
