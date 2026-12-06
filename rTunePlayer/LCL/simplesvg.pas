unit SimpleSVG;

// Renders SVG images into a raw RGBA pixel buffer.
// No dependencies on Graphics/Windows — works headless like WebPDec.
// Author: www.xelitan.com
// License: MIT

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Math, DOM, XMLRead;

// Renders SVG text into a contiguous RGBA buffer (row-major, 4 bytes/pixel).
// Returns True on success. Caller must free the returned buffer with FreeMem.
function RenderSimpleSVGToRGBA(const ASVGText: string;
  ABitmapW, ABitmapH: Integer; out Pixels: PByte;
  out OutW, OutH: Integer): Boolean;

implementation

var
  CSSClassStyles: TStringList = nil;

type
  TMatrix2D = record
    A, B, C, D, E, F: Double;
  end;

  TRenderState = record
    ViewX, ViewY, ViewW, ViewH: Double;
    BitmapW, BitmapH: Integer;
    CTM: TMatrix2D;
  end;

  TPt = record
    X, Y: Integer;
  end;

  TColor32 = packed record
    R, G, B, A: Byte;
  end;

  { --------------------------------------------------------- }
  { Minimal software rasterizer (RGBA)                        }
  { --------------------------------------------------------- }

  { TRaster }

  TRaster = class
  public
    Buf: PByte;
    W, H: Integer;

    constructor Create(AW, AH: Integer);
    procedure ClearWhite;
    procedure ClearBlack;
    procedure SetPixel(X, Y: Integer; C: TColor32);
    procedure FillRect(X1, Y1, X2, Y2: Integer; C: TColor32);
    procedure Line(X1, Y1, X2, Y2: Integer; C: TColor32; Width: Integer);
    procedure Polygon(const Pts: array of TPt; C: TColor32);
    procedure FillPolyPolygon(const Pts: array of TPt;
      const Counts: array of Integer; C: TColor32);
    procedure Ellipse(X1, Y1, X2, Y2: Integer; Fill: TColor32;
      Stroke: TColor32; StrokeW: Integer; HasFill, HasStroke: Boolean);
    procedure Rectangle(X1, Y1, X2, Y2: Integer; Fill: TColor32;
      Stroke: TColor32; StrokeW: Integer; HasFill, HasStroke: Boolean);
  end;

{ ================= TRaster ================= }

constructor TRaster.Create(AW, AH: Integer);
begin
  inherited Create;
  W := AW;
  H := AH;
  Buf := AllocMem(W * H * 4);
end;

procedure TRaster.ClearWhite;
var
  P: PCardinal;
  i, n: Integer;
begin
  P := PCardinal(Buf);
  n := W * H;
  // RGBA white opaque = $FFFFFFFF
  for i := 0 to n - 1 do
    P[i] := $FFFFFFFF;
end;

procedure TRaster.ClearBlack;  // или оставь имя, но обнуляй всё
var
  I: Integer;
begin
  for I := 0 to W * H * 4 - 1 do
    Buf[I] := 0;
end;

procedure TRaster.SetPixel(X, Y: Integer; C: TColor32);
var
  P: PByte;
  A, IA, OutA: Integer;
begin
  if (X < 0) or (Y < 0) or (X >= W) or (Y >= H) then Exit;
  if C.A = 0 then Exit;
  P := Buf + (Y * W + X) * 4;

  if C.A = 255 then
  begin
    P[0] := C.R; P[1] := C.G; P[2] := C.B; P[3] := 255;
    Exit;
  end;

  // source-over: dst = src + dst*(1 - srcA)
  A  := C.A;
  IA := 255 - A;
  OutA := A + (P[3] * IA) div 255;

  if OutA = 0 then
  begin
    P[0] := 0; P[1] := 0; P[2] := 0; P[3] := 0;
    Exit;
  end;

  P[0] := Byte((C.R * A + P[0] * P[3] * IA div 255) div OutA);
  P[1] := Byte((C.G * A + P[1] * P[3] * IA div 255) div OutA);
  P[2] := Byte((C.B * A + P[2] * P[3] * IA div 255) div OutA);
  P[3] := Byte(OutA);
end;

procedure TRaster.FillRect(X1, Y1, X2, Y2: Integer; C: TColor32);
var
  X, Y: Integer;
begin
  if X1 > X2 then begin X := X1; X1 := X2; X2 := X; end;
  if Y1 > Y2 then begin Y := Y1; Y1 := Y2; Y2 := Y; end;
  for Y := Y1 to Y2 do
    for X := X1 to X2 do
      SetPixel(X, Y, C);
end;

procedure TRaster.Line(X1, Y1, X2, Y2: Integer; C: TColor32; Width: Integer);
var
  DX, DY, SX, SY, Err, E2, I, R: Integer;
begin
  if Width < 1 then Width := 1;
  R := Width div 2;
  DX := Abs(X2 - X1);
  DY := -Abs(Y2 - Y1);
  if X1 < X2 then SX := 1 else SX := -1;
  if Y1 < Y2 then SY := 1 else SY := -1;
  Err := DX + DY;
  while True do
  begin
    if Width = 1 then
      SetPixel(X1, Y1, C)
    else
      for I := -R to R do
        FillRect(X1 - R, Y1 + I, X1 + R, Y1 + I, C);
    if (X1 = X2) and (Y1 = Y2) then Break;
    E2 := 2 * Err;
    if E2 >= DY then begin Err := Err + DY; Inc(X1, SX); end;
    if E2 <= DX then begin Err := Err + DX; Inc(Y1, SY); end;
  end;
end;

// Scanline polygon fill (even-odd via nonzero? — even-odd/ALTERNATE)
procedure TRaster.Polygon(const Pts: array of TPt; C: TColor32);
var
  N, I, J, Y, MinY, MaxY, X1, Y1, X2, Y2: Integer;
  Xs: array of Double;
  XCount: Integer;
  X, T: Double;
  SwapI: Integer;
  SwapD: Double;
begin
  N := Length(Pts);
  if N < 3 then Exit;
  MinY := Pts[0].Y;
  MaxY := Pts[0].Y;
  for I := 1 to N - 1 do
  begin
    if Pts[I].Y < MinY then MinY := Pts[I].Y;
    if Pts[I].Y > MaxY then MaxY := Pts[I].Y;
  end;
  if MinY < 0 then MinY := 0;
  if MaxY >= H then MaxY := H - 1;

  SetLength(Xs, N);
  for Y := MinY to MaxY do
  begin
    XCount := 0;
    J := N - 1;
    for I := 0 to N - 1 do
    begin
      Y1 := Pts[J].Y; Y2 := Pts[I].Y;
      X1 := Pts[J].X; X2 := Pts[I].X;
      if ((Y1 <= Y) and (Y2 > Y)) or ((Y2 <= Y) and (Y1 > Y)) then
      begin
        T := (Y - Y1) / (Y2 - Y1);
        Xs[XCount] := X1 + T * (X2 - X1);
        Inc(XCount);
      end;
      J := I;
    end;

    // sort Xs[0..XCount-1]
    for I := 0 to XCount - 2 do
      for J := I + 1 to XCount - 1 do
        if Xs[I] > Xs[J] then
        begin
          SwapD := Xs[I]; Xs[I] := Xs[J]; Xs[J] := SwapD;
        end;

    I := 0;
    while I + 1 < XCount do
    begin
      X := Xs[I];
      while X <= Xs[I + 1] do
      begin
        SetPixel(Round(X), Y, C);
        X := X + 1;
      end;
      Inc(I, 2);
    end;
  end;
  // suppress hint
  SwapI := 0; if SwapI <> 0 then Exit;
end;

procedure TRaster.FillPolyPolygon(const Pts: array of TPt;
  const Counts: array of Integer; C: TColor32);
var
  I, Base: Integer;
begin
  // even-odd across all sub-paths: fill each independently.
  // (Аппроксимация — для логотипов достаточно.)
  Base := 0;
  for I := 0 to High(Counts) do
  begin
    if Counts[I] >= 3 then
      Polygon(Slice(Pts, Counts[I]), C);
    Inc(Base, Counts[I]);
  end;
end;

procedure TRaster.Ellipse(X1, Y1, X2, Y2: Integer; Fill: TColor32;
  Stroke: TColor32; StrokeW: Integer; HasFill, HasStroke: Boolean);
var
  CX, CY, RX, RY: Double;
  X, Y: Integer;
  DX, DY: Double;
  D2: Double;
begin
  if X1 > X2 then begin X := X1; X1 := X2; X2 := X; end;
  if Y1 > Y2 then begin Y := Y1; Y1 := Y2; Y2 := Y; end;
  CX := (X1 + X2) / 2;
  CY := (Y1 + Y2) / 2;
  RX := (X2 - X1) / 2;
  RY := (Y2 - Y1) / 2;
  if (RX <= 0) or (RY <= 0) then Exit;

  for Y := Y1 to Y2 do
    for X := X1 to X2 do
    begin
      DX := (X - CX) / RX;
      DY := (Y - CY) / RY;
      D2 := DX * DX + DY * DY;
      if HasFill and (D2 <= 1.0) then
        SetPixel(X, Y, Fill)
      else if HasStroke then
      begin
        // outer ring only
        if (D2 > 1.0) and (D2 <= Sqr(1.0 + StrokeW / Math.Max(RX, RY))) then
          SetPixel(X, Y, Stroke);
      end;
    end;
end;

procedure TRaster.Rectangle(X1, Y1, X2, Y2: Integer; Fill: TColor32;
  Stroke: TColor32; StrokeW: Integer; HasFill, HasStroke: Boolean);
var
  T: Integer;
begin
  if X1 > X2 then begin T := X1; X1 := X2; X2 := T; end;
  if Y1 > Y2 then begin T := Y1; Y1 := Y2; Y2 := T; end;
  if HasFill then
    FillRect(X1, Y1, X2, Y2, Fill);
  if HasStroke then
  begin
    Line(X1, Y1, X2, Y1, Stroke, StrokeW);
    Line(X2, Y1, X2, Y2, Stroke, StrokeW);
    Line(X2, Y2, X1, Y2, Stroke, StrokeW);
    Line(X1, Y2, X1, Y1, Stroke, StrokeW);
  end;
end;

{ ================= helpers ================= }

function IdentityMatrix: TMatrix2D;
begin
  Result.A := 1; Result.B := 0;
  Result.C := 0; Result.D := 1;
  Result.E := 0; Result.F := 0;
end;

function MatMul(const M1, M2: TMatrix2D): TMatrix2D;
begin
  Result.A := M1.A * M2.A + M1.C * M2.B;
  Result.B := M1.B * M2.A + M1.D * M2.B;
  Result.C := M1.A * M2.C + M1.C * M2.D;
  Result.D := M1.B * M2.C + M1.D * M2.D;
  Result.E := M1.A * M2.E + M1.C * M2.F + M1.E;
  Result.F := M1.B * M2.E + M1.D * M2.F + M1.F;
end;

function GetAttr(ANode: TDOMNode; const AName: string; const ADefault: string = ''): string;
var
  Attr: TDOMNode;
begin
  Result := ADefault;
  if (ANode = nil) or (ANode.Attributes = nil) then Exit;
  Attr := ANode.Attributes.GetNamedItem(AName);
  if Attr <> nil then
    Result := Attr.NodeValue;
end;

function TrimUnit(const S: string): string;
var
  I: Integer;
begin
  Result := Trim(S);
  I := Length(Result);
  while (I > 0) and (Result[I] in ['a'..'z', 'A'..'Z', '%']) do
  begin
    Delete(Result, I, 1);
    Dec(I);
  end;
end;

function StrToFloatSafe(const S: string; const ADefault: Double = 0.0): Double;
var
  FS: TFormatSettings;
  T: string;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  T := TrimUnit(Trim(S));
  T := StringReplace(T, ',', '.', [rfReplaceAll]);
  Result := ADefault;
  if T = '' then Exit;
  try
    Result := StrToFloat(T, FS);
  except
    Result := ADefault;
  end;
end;

function ParseIntSafe(const S: string; const ADefault: Integer = 0): Integer;
begin
  Result := Round(StrToFloatSafe(S, ADefault));
end;

function ClampByte(Value: Integer): Byte;
begin
  if Value < 0 then Exit(0);
  if Value > 255 then Exit(255);
  Result := Value;
end;

function SplitNumbers(const S: string): TStringList;
var
  T: string;
begin
  Result := TStringList.Create;
  T := Trim(S);
  T := StringReplace(T, #13, ' ', [rfReplaceAll]);
  T := StringReplace(T, #10, ' ', [rfReplaceAll]);
  T := StringReplace(T, #9,  ' ', [rfReplaceAll]);
  T := StringReplace(T, ',', ' ', [rfReplaceAll]);
  while Pos('  ', T) > 0 do
    T := StringReplace(T, '  ', ' ', [rfReplaceAll]);
  Result.Delimiter := ' ';
  Result.StrictDelimiter := False;
  Result.DelimitedText := T;
end;

// Возвращает 0xAARRGGBB. A=0 означает "нет цвета".
function ParseSVGColor32(const S: string; const ADefault: Cardinal = 0): Cardinal;
var
  T: string;
  R, G, B: Integer;
  Parts: TStringList;
begin
  T := LowerCase(Trim(S));
  if (T = '') or (T = 'none') then Exit(0);

  if T[1] = '#' then
  begin
    if Length(T) = 7 then
    begin
      R := StrToIntDef('$' + Copy(T, 2, 2), 0);
      G := StrToIntDef('$' + Copy(T, 4, 2), 0);
      B := StrToIntDef('$' + Copy(T, 6, 2), 0);
      Exit($FF000000 or (Cardinal(R) shl 16) or (Cardinal(G) shl 8) or Cardinal(B));
    end
    else if Length(T) = 4 then
    begin
      R := StrToIntDef('$' + Copy(T, 2, 1) + Copy(T, 2, 1), 0);
      G := StrToIntDef('$' + Copy(T, 3, 1) + Copy(T, 3, 1), 0);
      B := StrToIntDef('$' + Copy(T, 4, 1) + Copy(T, 4, 1), 0);
      Exit($FF000000 or (Cardinal(R) shl 16) or (Cardinal(G) shl 8) or Cardinal(B));
    end;
  end;

  if Pos('rgb(', T) = 1 then
  begin
    T := Copy(T, 5, Length(T) - 4);
    if (Length(T) > 0) and (T[Length(T)] = ')') then
      Delete(T, Length(T), 1);
    Parts := TStringList.Create;
    try
      Parts.Delimiter := ',';
      Parts.StrictDelimiter := True;
      Parts.DelimitedText := T;
      if Parts.Count >= 3 then
      begin
        R := ClampByte(ParseIntSafe(Trim(Parts[0]), 0));
        G := ClampByte(ParseIntSafe(Trim(Parts[1]), 0));
        B := ClampByte(ParseIntSafe(Trim(Parts[2]), 0));
        Exit($FF000000 or (Cardinal(R) shl 16) or (Cardinal(G) shl 8) or Cardinal(B));
      end;
    finally
      Parts.Free;
    end;
  end;

  if T = 'black'   then Exit($FF000000);
  if T = 'white'   then Exit($FFFFFFFF);
  if T = 'red'     then Exit($FFFF0000);
  if T = 'green'   then Exit($FF008000);
  if T = 'blue'    then Exit($FF0000FF);
  if T = 'yellow'  then Exit($FFFFFF00);
  if T = 'gray'    then Exit($FF808080);
  if T = 'grey'    then Exit($FF808080);
  if T = 'silver'  then Exit($FFC0C0C0);
  if T = 'maroon'  then Exit($FF800000);
  if T = 'navy'    then Exit($FF000080);
  if T = 'lime'    then Exit($FF00FF00);
  if T = 'fuchsia' then Exit($FFFF00FF);
  if T = 'aqua'    then Exit($FF00FFFF);
  if T = 'teal'    then Exit($FF008080);
  if T = 'purple'  then Exit($FF800080);
  if T = 'olive'   then Exit($FF808000);
  if T = 'orange'  then Exit($FFFFA500);

  Result := ADefault;
end;

function Color32ToRec(C: Cardinal): TColor32;
begin
  Result.A := Byte(C shr 24);
  Result.R := Byte(C shr 16);
  Result.G := Byte(C shr 8);
  Result.B := Byte(C);
end;

function GetStyleProp(const StyleText, PropName: string): string;
var
  Parts: TStringList;
  I, P: Integer;
  S, K, V: string;
begin
  Result := '';
  Parts := TStringList.Create;
  try
    Parts.Delimiter := ';';
    Parts.StrictDelimiter := False;
    Parts.DelimitedText := StyleText;
    for I := 0 to Parts.Count - 1 do
    begin
      S := Trim(Parts[I]);
      P := Pos(':', S);
      if P > 0 then
      begin
        K := LowerCase(Trim(Copy(S, 1, P - 1)));
        V := Trim(Copy(S, P + 1, MaxInt));
        if K = LowerCase(PropName) then
          Exit(V);
      end;
    end;
  finally
    Parts.Free;
  end;
end;

function CollapseCSSWhitespace(const S: string): string;
var
  I: Integer;
begin
  Result := S;
  for I := 1 to Length(Result) do
    if Result[I] in [#9, #10, #13] then
      Result[I] := ' ';
  while Pos('  ', Result) > 0 do
    Result := StringReplace(Result, '  ', ' ', [rfReplaceAll]);
  Result := Trim(Result);
end;

procedure ParseCSSStyleText(const CSS: string);
var
  T, Selector, Body, ClassName: string;
  P, OpenBrace, CloseBrace, DotPos, I, J: Integer;
  Selectors: TStringList;
begin
  if CSSClassStyles = nil then
  begin
    CSSClassStyles := TStringList.Create;
    CSSClassStyles.CaseSensitive := False;
    CSSClassStyles.NameValueSeparator := '=';
  end;

  T := CollapseCSSWhitespace(CSS);
  P := 1;
  while P <= Length(T) do
  begin
    OpenBrace := Pos('{', Copy(T, P, MaxInt));
    if OpenBrace = 0 then Break;
    OpenBrace := P + OpenBrace - 1;

    CloseBrace := Pos('}', Copy(T, OpenBrace + 1, MaxInt));
    if CloseBrace = 0 then Break;
    CloseBrace := OpenBrace + CloseBrace;

    Selector := Trim(Copy(T, P, OpenBrace - P));
    Body := Trim(Copy(T, OpenBrace + 1, CloseBrace - OpenBrace - 1));

    Selectors := TStringList.Create;
    try
      Selectors.Delimiter := ',';
      Selectors.StrictDelimiter := True;
      Selectors.DelimitedText := Selector;
      for I := 0 to Selectors.Count - 1 do
      begin
        Selector := Trim(Selectors[I]);
        DotPos := Pos('.', Selector);
        if DotPos > 0 then
        begin
          ClassName := Copy(Selector, DotPos + 1, MaxInt);
          J := 1;
          while (J <= Length(ClassName)) and (ClassName[J] in
            ['a'..'z','A'..'Z','0'..'9','_','-']) do
            Inc(J);
          ClassName := Copy(ClassName, 1, J - 1);
          if ClassName <> '' then
            CSSClassStyles.Values[LowerCase(ClassName)] := Body;
        end;
      end;
    finally
      Selectors.Free;
    end;

    P := CloseBrace + 1;
  end;
end;

procedure CollectCSSStyles(ANode: TDOMNode);
var
  Child: TDOMNode;
  CSS: string;
begin
  if ANode = nil then Exit;
  if (ANode is TDOMElement) and (LowerCase(ANode.NodeName) = 'style') then
  begin
    CSS := '';
    Child := ANode.FirstChild;
    while Child <> nil do
    begin
      CSS := CSS + Child.NodeValue;
      Child := Child.NextSibling;
    end;
    ParseCSSStyleText(CSS);
    Exit;
  end;
  Child := ANode.FirstChild;
  while Child <> nil do
  begin
    CollectCSSStyles(Child);
    Child := Child.NextSibling;
  end;
end;

function GetClassStyleProp(ANode: TDOMNode; const PropName: string): string;
var
  Classes, ClassName, StyleText, V: string;
  I: Integer;
  Parts: TStringList;
begin
  Result := '';
  if CSSClassStyles = nil then Exit;
  Classes := Trim(GetAttr(ANode, 'class', ''));
  if Classes = '' then Exit;

  Parts := TStringList.Create;
  try
    Classes := StringReplace(Classes, #9, ' ', [rfReplaceAll]);
    Classes := StringReplace(Classes, #10, ' ', [rfReplaceAll]);
    Classes := StringReplace(Classes, #13, ' ', [rfReplaceAll]);
    while Pos('  ', Classes) > 0 do
      Classes := StringReplace(Classes, '  ', ' ', [rfReplaceAll]);

    Parts.Delimiter := ' ';
    Parts.StrictDelimiter := True;
    Parts.DelimitedText := Classes;

    for I := 0 to Parts.Count - 1 do
    begin
      ClassName := LowerCase(Trim(Parts[I]));
      if ClassName = '' then Continue;
      StyleText := CSSClassStyles.Values[ClassName];
      if StyleText <> '' then
      begin
        V := GetStyleProp(StyleText, PropName);
        if V <> '' then Exit(V);
      end;
    end;
  finally
    Parts.Free;
  end;
end;

function GetAttrOrStyle(ANode: TDOMNode; const AName, ADefault: string): string;
var
  V, StyleText: string;
begin
  StyleText := GetAttr(ANode, 'style', '');
  if StyleText <> '' then
  begin
    V := GetStyleProp(StyleText, AName);
    if V <> '' then Exit(V);
  end;
  V := GetClassStyleProp(ANode, AName);
  if V <> '' then Exit(V);
  V := GetAttr(ANode, AName, '');
  if V <> '' then Exit(V);
  Result := ADefault;
end;

procedure ApplyStyle(ANode: TDOMNode; R: TRaster; const State: TRenderState;
  out FillC, StrokeC: TColor32; out StrokeW: Integer;
  out HasFill, HasStroke: Boolean);
var
  FillColor, StrokeColor: Cardinal;
  SW, CTMScale, ViewScale, PixelWidth: Double;
begin
  FillColor := ParseSVGColor32(GetAttrOrStyle(ANode, 'fill', 'black'), $FF000000);
  StrokeColor := ParseSVGColor32(GetAttrOrStyle(ANode, 'stroke', 'none'), 0);
  SW := StrToFloatSafe(GetAttrOrStyle(ANode, 'stroke-width', '1'), 1.0);

  HasFill := FillColor <> 0;
  HasStroke := StrokeColor <> 0;

  FillC := Color32ToRec(FillColor);
  StrokeC := Color32ToRec(StrokeColor);

  CTMScale := Sqrt(Abs(State.CTM.A * State.CTM.D - State.CTM.B * State.CTM.C));
  ViewScale := Sqrt((State.BitmapW / Math.Max(State.ViewW, 1e-12)) *
                    (State.BitmapH / Math.Max(State.ViewH, 1e-12)));
  PixelWidth := SW * CTMScale * ViewScale;
  StrokeW := Max(1, Round(PixelWidth));
  // suppress unused warning
  if R = nil then Exit;
end;

procedure MapPoint(SX, SY: Double; const S: TRenderState; out PX, PY: Integer);
var
  TX, TY: Double;
begin
  TX := S.CTM.A * SX + S.CTM.C * SY + S.CTM.E;
  TY := S.CTM.B * SX + S.CTM.D * SY + S.CTM.F;
  if Abs(S.ViewW) < 1e-12 then
    PX := Round(TX)
  else
    PX := Round((TX - S.ViewX) * S.BitmapW / S.ViewW);
  if Abs(S.ViewH) < 1e-12 then
    PY := Round(TY)
  else
    PY := Round((TY - S.ViewY) * S.BitmapH / S.ViewH);
end;

procedure ParseViewBox(const S: string; out VX, VY, VW, VH: Double);
var
  Parts: TStringList;
begin
  VX := 0; VY := 0; VW := 0; VH := 0;
  Parts := SplitNumbers(S);
  try
    if Parts.Count >= 4 then
    begin
      VX := StrToFloatSafe(Parts[0], 0);
      VY := StrToFloatSafe(Parts[1], 0);
      VW := StrToFloatSafe(Parts[2], 0);
      VH := StrToFloatSafe(Parts[3], 0);
    end;
  finally
    Parts.Free;
  end;
end;

function ExtractParens(const S: string; var P: Integer): string;
var
  Start, Depth: Integer;
begin
  Result := '';
  while (P <= Length(S)) and (S[P] <> '(') do Inc(P);
  if P > Length(S) then Exit;
  Inc(P);
  Start := P;
  Depth := 1;
  while (P <= Length(S)) and (Depth > 0) do
  begin
    if S[P] = '(' then Inc(Depth)
    else if S[P] = ')' then Dec(Depth);
    Inc(P);
  end;
  Result := Copy(S, Start, P - Start - 1);
end;

function ParseTransform(const TransformText: string): TMatrix2D;
var
  T: string;
  P, FuncEnd: Integer;
  FuncName, Inside: string;
  Parts: TStringList;
  M: TMatrix2D;
  Angle, CX, CY, Rad, Cos_A, Sin_A: Double;
begin
  Result := IdentityMatrix;
  T := LowerCase(Trim(TransformText));
  P := 1;

  while P <= Length(T) do
  begin
    while (P <= Length(T)) and (T[P] <= ' ') do Inc(P);
    if P > Length(T) then Break;

    FuncEnd := P;
    while (FuncEnd <= Length(T)) and (T[FuncEnd] <> '(') do Inc(FuncEnd);
    FuncName := Trim(Copy(T, P, FuncEnd - P));
    P := FuncEnd;

    Inside := ExtractParens(T, P);
    Parts := SplitNumbers(Inside);
    try
      M := IdentityMatrix;

      if FuncName = 'matrix' then
      begin
        if Parts.Count >= 6 then
        begin
          M.A := StrToFloatSafe(Parts[0], 1);
          M.B := StrToFloatSafe(Parts[1], 0);
          M.C := StrToFloatSafe(Parts[2], 0);
          M.D := StrToFloatSafe(Parts[3], 1);
          M.E := StrToFloatSafe(Parts[4], 0);
          M.F := StrToFloatSafe(Parts[5], 0);
        end;
      end
      else if FuncName = 'translate' then
      begin
        M.E := StrToFloatSafe(Parts[0], 0);
        if Parts.Count >= 2 then
          M.F := StrToFloatSafe(Parts[1], 0)
        else
          M.F := 0;
      end
      else if FuncName = 'scale' then
      begin
        M.A := StrToFloatSafe(Parts[0], 1);
        if Parts.Count >= 2 then
          M.D := StrToFloatSafe(Parts[1], 1)
        else
          M.D := M.A;
      end
      else if FuncName = 'rotate' then
      begin
        Angle := StrToFloatSafe(Parts[0], 0);
        Rad   := DegToRad(Angle);
        Cos_A := Cos(Rad);
        Sin_A := Sin(Rad);
        if Parts.Count >= 3 then
        begin
          CX := StrToFloatSafe(Parts[1], 0);
          CY := StrToFloatSafe(Parts[2], 0);
          M.A :=  Cos_A; M.B := Sin_A;
          M.C := -Sin_A; M.D := Cos_A;
          M.E := CX - Cos_A * CX + Sin_A * CY;
          M.F := CY - Sin_A * CX - Cos_A * CY;
        end
        else
        begin
          M.A :=  Cos_A; M.B := Sin_A;
          M.C := -Sin_A; M.D := Cos_A;
        end;
      end
      else if FuncName = 'skewx' then
        M.C := Tan(DegToRad(StrToFloatSafe(Parts[0], 0)))
      else if FuncName = 'skewy' then
        M.B := Tan(DegToRad(StrToFloatSafe(Parts[0], 0)));

      Result := MatMul(Result, M);
    finally
      Parts.Free;
    end;

    while (P <= Length(T)) and ((T[P] <= ' ') or (T[P] = ',')) do Inc(P);
  end;
end;

function TokenizePathData(const S: string): TStringList;
var
  I, L: Integer;
  C: Char;
  Tok: string;

  function IsCmd(Ch: Char): Boolean;
  begin
    Result := Ch in ['M','m','L','l','H','h','V','v',
                     'C','c','S','s','Q','q','T','t','A','a','Z','z'];
  end;
begin
  Result := TStringList.Create;
  I := 1;
  L := Length(S);
  while I <= L do
  begin
    C := S[I];
    if (C <= ' ') or (C = ',') then begin Inc(I); Continue; end;
    if IsCmd(C) then begin Result.Add(C); Inc(I); Continue; end;
    if C in ['+','-','0'..'9','.'] then
    begin
      Tok := '';
      if C in ['+','-'] then begin Tok := Tok + C; Inc(I); end;
      while (I <= L) and (S[I] in ['0'..'9','.']) do
      begin
        Tok := Tok + S[I]; Inc(I);
      end;
      if (I <= L) and (S[I] in ['e','E']) then
      begin
        Tok := Tok + S[I]; Inc(I);
        if (I <= L) and (S[I] in ['+','-']) then
        begin Tok := Tok + S[I]; Inc(I); end;
        while (I <= L) and (S[I] in ['0'..'9']) do
        begin Tok := Tok + S[I]; Inc(I); end;
      end;
      if Tok <> '' then Result.Add(Tok);
      Continue;
    end;
    Inc(I);
  end;
end;

function IsPathCommand(const S: string): Boolean;
begin
  Result := (Length(S) = 1) and
    (S[1] in ['M','m','L','l','H','h','V','v',
              'C','c','S','s','Q','q','T','t','A','a','Z','z']);
end;

procedure CubicBezierPoint(T, X0, Y0, X1, Y1, X2, Y2, X3, Y3: Double;
  out X, Y: Double);
var
  MT, MT2, T2: Double;
begin
  MT := 1.0 - T;
  MT2 := MT * MT;
  T2 := T * T;
  X := MT2 * MT * X0 + 3.0 * MT2 * T * X1 + 3.0 * MT * T2 * X2 + T2 * T * X3;
  Y := MT2 * MT * Y0 + 3.0 * MT2 * T * Y1 + 3.0 * MT * T2 * Y2 + T2 * T * Y3;
end;

procedure QuadraticBezierPoint(T, X0, Y0, X1, Y1, X2, Y2: Double;
  out X, Y: Double);
var
  MT: Double;
begin
  MT := 1.0 - T;
  X := MT * MT * X0 + 2.0 * MT * T * X1 + T * T * X2;
  Y := MT * MT * Y0 + 2.0 * MT * T * Y1 + T * T * Y2;
end;

function VectorAngle(const UX, UY, VX, VY: Double): Double;
var
  DotV, LenP, A: Double;
begin
  LenP := Hypot(UX, UY) * Hypot(VX, VY);
  if LenP < 1e-20 then Exit(0);
  DotV := UX * VX + UY * VY;
  A := DotV / LenP;
  if A < -1 then A := -1;
  if A > 1 then A := 1;
  Result := ArcCos(A);
  if (UX * VY - UY * VX) < 0 then Result := -Result;
end;

procedure DrawPolylineOrPolygon(ANode: TDOMNode; R: TRaster;
  const State: TRenderState; Closed: Boolean);
var
  Parts: TStringList;
  Pts: array of TPt;
  I, Cnt, PX, PY: Integer;
  X, Y: Double;
  FillC, StrokeC: TColor32;
  StrokeW: Integer;
  HasFill, HasStroke: Boolean;
begin
  Parts := SplitNumbers(GetAttr(ANode, 'points', ''));
  try
    Cnt := Parts.Count div 2;
    if Cnt <= 0 then Exit;

    SetLength(Pts, Cnt);
    for I := 0 to Cnt - 1 do
    begin
      X := StrToFloatSafe(Parts[I * 2], 0);
      Y := StrToFloatSafe(Parts[I * 2 + 1], 0);
      MapPoint(X, Y, State, PX, PY);
      Pts[I].X := PX; Pts[I].Y := PY;
    end;

    ApplyStyle(ANode, R, State, FillC, StrokeC, StrokeW, HasFill, HasStroke);

    if Closed and HasFill then
      R.Polygon(Pts, FillC);

    if HasStroke then
    begin
      for I := 0 to Cnt - 2 do
        R.Line(Pts[I].X, Pts[I].Y, Pts[I+1].X, Pts[I+1].Y, StrokeC, StrokeW);
      if Closed then
        R.Line(Pts[Cnt-1].X, Pts[Cnt-1].Y, Pts[0].X, Pts[0].Y, StrokeC, StrokeW);
    end;
  finally
    Parts.Free;
  end;
end;

procedure DrawPath(ANode: TDOMNode; R: TRaster; const State: TRenderState);
const
  MAX_BEZIER_STEPS = 12;
  MAX_ARC_SEGMENTS_PER_PI = 12;
  CURVE_PIXELS_PER_SEGMENT = 6.0;
type
  TSubPath = record
    Pts: array of TPt;
    Closed: Boolean;
  end;
var
  D, Cmd: string;
  Tokens: TStringList;
  I: Integer;
  CurX, CurY: Double;
  StartX, StartY: Double;
  X, Y: Double;
  FillC, StrokeC: TColor32;
  StrokeW: Integer;
  HasFill, HasStroke: Boolean;

  LastC2X, LastC2Y: Double;
  LastQ1X, LastQ1Y: Double;
  PrevCmd: Char;

  Pts: array of TPt;
  PtsCount, PtsCapacity: Integer;

  SubPaths: array of TSubPath;
  SubPathCount, SubPathCapacity: Integer;

  AllPts: array of TPt;
  Counts: array of LongInt;
  TotalPts, FJ, FK, SJ: Integer;

  procedure EnsurePtsCapacity(Needed: Integer);
  begin
    if Needed <= PtsCapacity then Exit;
    if PtsCapacity < 64 then PtsCapacity := 64;
    while PtsCapacity < Needed do PtsCapacity := PtsCapacity * 2;
    SetLength(Pts, PtsCapacity);
  end;

  procedure EnsureSubPathCapacity(Needed: Integer);
  begin
    if Needed <= SubPathCapacity then Exit;
    if SubPathCapacity < 8 then SubPathCapacity := 8;
    while SubPathCapacity < Needed do SubPathCapacity := SubPathCapacity * 2;
    SetLength(SubPaths, SubPathCapacity);
  end;

  procedure AddPoint(AX, AY: Double);
  var
    PX, PY: Integer;
  begin
    MapPoint(AX, AY, State, PX, PY);
    if (PtsCount > 0) and (Pts[PtsCount - 1].X = PX) and
       (Pts[PtsCount - 1].Y = PY) then Exit;
    EnsurePtsCapacity(PtsCount + 1);
    Pts[PtsCount].X := PX;
    Pts[PtsCount].Y := PY;
    Inc(PtsCount);
  end;

  function ScreenDist(AX, AY, BX, BY: Double): Double;
  var
    PX1, PY1, PX2, PY2: Integer;
  begin
    MapPoint(AX, AY, State, PX1, PY1);
    MapPoint(BX, BY, State, PX2, PY2);
    Result := Hypot(PX2 - PX1, PY2 - PY1);
  end;

  function CurveStepCount(ApproxPixelLen: Double): Integer;
  begin
    Result := Ceil(ApproxPixelLen / CURVE_PIXELS_PER_SEGMENT);
    if Result < 2 then Result := 2;
    if Result > MAX_BEZIER_STEPS then Result := MAX_BEZIER_STEPS;
  end;

  procedure CommitSubPath(Closed: Boolean);
  begin
    if PtsCount >= 2 then
    begin
      EnsureSubPathCapacity(SubPathCount + 1);
      SetLength(SubPaths[SubPathCount].Pts, PtsCount);
      Move(Pts[0], SubPaths[SubPathCount].Pts[0], PtsCount * SizeOf(TPt));
      SubPaths[SubPathCount].Closed := Closed;
      Inc(SubPathCount);
    end;
    PtsCount := 0;
  end;

  procedure BeginSubPath(AX, AY: Double);
  begin
    CommitSubPath(False);
    AddPoint(AX, AY);
    StartX := AX; StartY := AY;
    CurX := AX; CurY := AY;
  end;

  procedure AddCubicBezier(X1, Y1, X2, Y2, X3, Y3: Double);
  var
    Step, Steps: Integer;
    T, BX, BY, Len: Double;
  begin
    Len := ScreenDist(CurX, CurY, X1, Y1) + ScreenDist(X1, Y1, X2, Y2) +
           ScreenDist(X2, Y2, X3, Y3);
    Steps := CurveStepCount(Len);
    for Step := 1 to Steps do
    begin
      T := Step / Steps;
      CubicBezierPoint(T, CurX, CurY, X1, Y1, X2, Y2, X3, Y3, BX, BY);
      AddPoint(BX, BY);
    end;
    CurX := X3; CurY := Y3;
    LastC2X := X2; LastC2Y := Y2;
  end;

  procedure AddQuadraticBezier(X1, Y1, X2, Y2: Double);
  var
    Step, Steps: Integer;
    T, BX, BY, Len: Double;
  begin
    Len := ScreenDist(CurX, CurY, X1, Y1) + ScreenDist(X1, Y1, X2, Y2);
    Steps := CurveStepCount(Len);
    for Step := 1 to Steps do
    begin
      T := Step / Steps;
      QuadraticBezierPoint(T, CurX, CurY, X1, Y1, X2, Y2, BX, BY);
      AddPoint(BX, BY);
    end;
    CurX := X2; CurY := Y2;
    LastQ1X := X1; LastQ1Y := Y1;
  end;

  procedure AddArc(RX, RY, XAxisRotation: Double;
    LargeArcFlag, SweepFlag: Integer; X2, Y2: Double);
  var
    X1, Y1: Double;
    Phi, CosPhi, SinPhi: Double;
    DX2, DY2: Double;
    X1p, Y1p: Double;
    RXa, RYa: Double;
    Lambda: Double;
    Num, Den, Factor: Double;
    CXp, CYp: Double;
    CX, CY: Double;
    Theta1, DeltaTheta: Double;
    Ux, Uy, Vx, Vy: Double;
    Segments, Step: Integer;
    TAng, PX, PY: Double;
  begin
    X1 := CurX; Y1 := CurY;
    if (Abs(X1 - X2) < 1e-12) and (Abs(Y1 - Y2) < 1e-12) then Exit;
    RXa := Abs(RX); RYa := Abs(RY);
    if (RXa < 1e-12) or (RYa < 1e-12) then
    begin
      CurX := X2; CurY := Y2;
      AddPoint(CurX, CurY);
      Exit;
    end;

    Phi := DegToRad(XAxisRotation);
    CosPhi := Cos(Phi); SinPhi := Sin(Phi);
    DX2 := (X1 - X2) / 2.0;
    DY2 := (Y1 - Y2) / 2.0;
    X1p := CosPhi * DX2 + SinPhi * DY2;
    Y1p := -SinPhi * DX2 + CosPhi * DY2;

    Lambda := Sqr(X1p) / Sqr(RXa) + Sqr(Y1p) / Sqr(RYa);
    if Lambda > 1.0 then
    begin
      Lambda := Sqrt(Lambda);
      RXa := RXa * Lambda;
      RYa := RYa * Lambda;
    end;

    Num := Sqr(RXa) * Sqr(RYa) - Sqr(RXa) * Sqr(Y1p) - Sqr(RYa) * Sqr(X1p);
    Den := Sqr(RXa) * Sqr(Y1p) + Sqr(RYa) * Sqr(X1p);
    if Abs(Den) < 1e-20 then Factor := 0
    else
    begin
      Factor := Num / Den;
      if Factor < 0 then Factor := 0;
      Factor := Sqrt(Factor);
    end;
    if LargeArcFlag = SweepFlag then Factor := -Factor;

    CXp := Factor * (RXa * Y1p / RYa);
    CYp := Factor * (-RYa * X1p / RXa);
    CX := CosPhi * CXp - SinPhi * CYp + (X1 + X2) / 2.0;
    CY := SinPhi * CXp + CosPhi * CYp + (Y1 + Y2) / 2.0;

    Ux := (X1p - CXp) / RXa;  Uy := (Y1p - CYp) / RYa;
    Vx := (-X1p - CXp) / RXa; Vy := (-Y1p - CYp) / RYa;
    Theta1 := VectorAngle(1, 0, Ux, Uy);
    DeltaTheta := VectorAngle(Ux, Uy, Vx, Vy);
    if (SweepFlag = 0) and (DeltaTheta > 0) then DeltaTheta := DeltaTheta - 2 * Pi
    else if (SweepFlag <> 0) and (DeltaTheta < 0) then DeltaTheta := DeltaTheta + 2 * Pi;

    Segments := Ceil(Abs(DeltaTheta) / Pi * MAX_ARC_SEGMENTS_PER_PI);
    if Segments < 1 then Segments := 1;

    for Step := 1 to Segments do
    begin
      TAng := Theta1 + DeltaTheta * (Step / Segments);
      PX := CX + CosPhi * RXa * Cos(TAng) - SinPhi * RYa * Sin(TAng);
      PY := CY + SinPhi * RXa * Cos(TAng) + CosPhi * RYa * Sin(TAng);
      AddPoint(PX, PY);
    end;
    CurX := X2; CurY := Y2;
  end;

  function NextIsNumber: Boolean;
  begin
    Result := (I < Tokens.Count) and (not IsPathCommand(Tokens[I]));
  end;

var
  X1, Y1, X2, Y2, X3, Y3: Double;
  RX1, RY1: Double;
  ARX, ARY, AXRot: Double;
  ALarge, ASweep: Integer;
begin
  ApplyStyle(ANode, R, State, FillC, StrokeC, StrokeW, HasFill, HasStroke);

  D := GetAttr(ANode, 'd', '');
  if D = '' then Exit;

  SubPathCount := 0;
  SubPathCapacity := 0;

  Tokens := TokenizePathData(D);
  try
    I := 0;
    Cmd := '';
    CurX := 0; CurY := 0;
    StartX := 0; StartY := 0;
    LastC2X := 0; LastC2Y := 0;
    LastQ1X := 0; LastQ1Y := 0;
    PrevCmd := #0;
    PtsCount := 0; PtsCapacity := 0;
    SetLength(Pts, 0);

    while I < Tokens.Count do
    begin
      if IsPathCommand(Tokens[I]) then
      begin
        Cmd := Tokens[I];
        Inc(I);
        if (Cmd = 'Z') or (Cmd = 'z') then
        begin
          AddPoint(StartX, StartY);
          CommitSubPath(True);
          CurX := StartX; CurY := StartY;
          PrevCmd := Cmd[1];
        end;
        Continue;
      end;

      if Cmd = '' then begin Inc(I); Continue; end;

      case Cmd[1] of
        'M':
          begin
            if I + 1 >= Tokens.Count then Break;
            X := StrToFloatSafe(Tokens[I], 0);
            Y := StrToFloatSafe(Tokens[I + 1], 0);
            BeginSubPath(X, Y);
            Inc(I, 2);
            Cmd := 'L'; PrevCmd := 'M';
          end;

        'm':
          begin
            if I + 1 >= Tokens.Count then Break;
            X := CurX + StrToFloatSafe(Tokens[I], 0);
            Y := CurY + StrToFloatSafe(Tokens[I + 1], 0);
            BeginSubPath(X, Y);
            Inc(I, 2);
            Cmd := 'l'; PrevCmd := 'm';
          end;

        'L':
          while (I + 1 < Tokens.Count) and NextIsNumber do
          begin
            X := StrToFloatSafe(Tokens[I], 0);
            Y := StrToFloatSafe(Tokens[I + 1], 0);
            CurX := X; CurY := Y;
            AddPoint(CurX, CurY);
            Inc(I, 2); PrevCmd := 'L';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'l':
          while (I + 1 < Tokens.Count) and NextIsNumber do
          begin
            CurX := CurX + StrToFloatSafe(Tokens[I], 0);
            CurY := CurY + StrToFloatSafe(Tokens[I + 1], 0);
            AddPoint(CurX, CurY);
            Inc(I, 2); PrevCmd := 'l';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'H':
          while (I < Tokens.Count) and NextIsNumber do
          begin
            CurX := StrToFloatSafe(Tokens[I], 0);
            AddPoint(CurX, CurY);
            Inc(I); PrevCmd := 'H';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'h':
          while (I < Tokens.Count) and NextIsNumber do
          begin
            CurX := CurX + StrToFloatSafe(Tokens[I], 0);
            AddPoint(CurX, CurY);
            Inc(I); PrevCmd := 'h';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'V':
          while (I < Tokens.Count) and NextIsNumber do
          begin
            CurY := StrToFloatSafe(Tokens[I], 0);
            AddPoint(CurX, CurY);
            Inc(I); PrevCmd := 'V';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'v':
          while (I < Tokens.Count) and NextIsNumber do
          begin
            CurY := CurY + StrToFloatSafe(Tokens[I], 0);
            AddPoint(CurX, CurY);
            Inc(I); PrevCmd := 'v';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'C':
          while (I + 5 < Tokens.Count) and NextIsNumber do
          begin
            X1 := StrToFloatSafe(Tokens[I + 0], 0);
            Y1 := StrToFloatSafe(Tokens[I + 1], 0);
            X2 := StrToFloatSafe(Tokens[I + 2], 0);
            Y2 := StrToFloatSafe(Tokens[I + 3], 0);
            X3 := StrToFloatSafe(Tokens[I + 4], 0);
            Y3 := StrToFloatSafe(Tokens[I + 5], 0);
            AddCubicBezier(X1, Y1, X2, Y2, X3, Y3);
            Inc(I, 6); PrevCmd := 'C';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'c':
          while (I + 5 < Tokens.Count) and NextIsNumber do
          begin
            X1 := CurX + StrToFloatSafe(Tokens[I + 0], 0);
            Y1 := CurY + StrToFloatSafe(Tokens[I + 1], 0);
            X2 := CurX + StrToFloatSafe(Tokens[I + 2], 0);
            Y2 := CurY + StrToFloatSafe(Tokens[I + 3], 0);
            X3 := CurX + StrToFloatSafe(Tokens[I + 4], 0);
            Y3 := CurY + StrToFloatSafe(Tokens[I + 5], 0);
            AddCubicBezier(X1, Y1, X2, Y2, X3, Y3);
            Inc(I, 6); PrevCmd := 'c';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'S':
          while (I + 3 < Tokens.Count) and NextIsNumber do
          begin
            if PrevCmd in ['C', 'c', 'S', 's'] then
            begin RX1 := 2 * CurX - LastC2X; RY1 := 2 * CurY - LastC2Y; end
            else begin RX1 := CurX; RY1 := CurY; end;
            X2 := StrToFloatSafe(Tokens[I + 0], 0);
            Y2 := StrToFloatSafe(Tokens[I + 1], 0);
            X3 := StrToFloatSafe(Tokens[I + 2], 0);
            Y3 := StrToFloatSafe(Tokens[I + 3], 0);
            AddCubicBezier(RX1, RY1, X2, Y2, X3, Y3);
            Inc(I, 4); PrevCmd := 'S';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        's':
          while (I + 3 < Tokens.Count) and NextIsNumber do
          begin
            if PrevCmd in ['C', 'c', 'S', 's'] then
            begin RX1 := 2 * CurX - LastC2X; RY1 := 2 * CurY - LastC2Y; end
            else begin RX1 := CurX; RY1 := CurY; end;
            X2 := CurX + StrToFloatSafe(Tokens[I + 0], 0);
            Y2 := CurY + StrToFloatSafe(Tokens[I + 1], 0);
            X3 := CurX + StrToFloatSafe(Tokens[I + 2], 0);
            Y3 := CurY + StrToFloatSafe(Tokens[I + 3], 0);
            AddCubicBezier(RX1, RY1, X2, Y2, X3, Y3);
            Inc(I, 4); PrevCmd := 's';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'Q':
          while (I + 3 < Tokens.Count) and NextIsNumber do
          begin
            X1 := StrToFloatSafe(Tokens[I + 0], 0);
            Y1 := StrToFloatSafe(Tokens[I + 1], 0);
            X2 := StrToFloatSafe(Tokens[I + 2], 0);
            Y2 := StrToFloatSafe(Tokens[I + 3], 0);
            AddQuadraticBezier(X1, Y1, X2, Y2);
            Inc(I, 4); PrevCmd := 'Q';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'q':
          while (I + 3 < Tokens.Count) and NextIsNumber do
          begin
            X1 := CurX + StrToFloatSafe(Tokens[I + 0], 0);
            Y1 := CurY + StrToFloatSafe(Tokens[I + 1], 0);
            X2 := CurX + StrToFloatSafe(Tokens[I + 2], 0);
            Y2 := CurY + StrToFloatSafe(Tokens[I + 3], 0);
            AddQuadraticBezier(X1, Y1, X2, Y2);
            Inc(I, 4); PrevCmd := 'q';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'T':
          while (I + 1 < Tokens.Count) and NextIsNumber do
          begin
            if PrevCmd in ['Q', 'q', 'T', 't'] then
            begin RX1 := 2 * CurX - LastQ1X; RY1 := 2 * CurY - LastQ1Y; end
            else begin RX1 := CurX; RY1 := CurY; end;
            X2 := StrToFloatSafe(Tokens[I + 0], 0);
            Y2 := StrToFloatSafe(Tokens[I + 1], 0);
            AddQuadraticBezier(RX1, RY1, X2, Y2);
            Inc(I, 2); PrevCmd := 'T';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        't':
          while (I + 1 < Tokens.Count) and NextIsNumber do
          begin
            if PrevCmd in ['Q', 'q', 'T', 't'] then
            begin RX1 := 2 * CurX - LastQ1X; RY1 := 2 * CurY - LastQ1Y; end
            else begin RX1 := CurX; RY1 := CurY; end;
            X2 := CurX + StrToFloatSafe(Tokens[I + 0], 0);
            Y2 := CurY + StrToFloatSafe(Tokens[I + 1], 0);
            AddQuadraticBezier(RX1, RY1, X2, Y2);
            Inc(I, 2); PrevCmd := 't';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'A':
          while (I + 6 < Tokens.Count) and NextIsNumber do
          begin
            ARX := StrToFloatSafe(Tokens[I + 0], 0);
            ARY := StrToFloatSafe(Tokens[I + 1], 0);
            AXRot := StrToFloatSafe(Tokens[I + 2], 0);
            ALarge := ParseIntSafe(Tokens[I + 3], 0);
            ASweep := ParseIntSafe(Tokens[I + 4], 0);
            X2 := StrToFloatSafe(Tokens[I + 5], 0);
            Y2 := StrToFloatSafe(Tokens[I + 6], 0);
            AddArc(ARX, ARY, AXRot, ALarge, ASweep, X2, Y2);
            Inc(I, 7); PrevCmd := 'A';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

        'a':
          while (I + 6 < Tokens.Count) and NextIsNumber do
          begin
            ARX := StrToFloatSafe(Tokens[I + 0], 0);
            ARY := StrToFloatSafe(Tokens[I + 1], 0);
            AXRot := StrToFloatSafe(Tokens[I + 2], 0);
            ALarge := ParseIntSafe(Tokens[I + 3], 0);
            ASweep := ParseIntSafe(Tokens[I + 4], 0);
            X2 := CurX + StrToFloatSafe(Tokens[I + 5], 0);
            Y2 := CurY + StrToFloatSafe(Tokens[I + 6], 0);
            AddArc(ARX, ARY, AXRot, ALarge, ASweep, X2, Y2);
            Inc(I, 7); PrevCmd := 'a';
            if (I < Tokens.Count) and IsPathCommand(Tokens[I]) then Break;
          end;

      else
        Inc(I);
      end;
    end;

    CommitSubPath(False);
  finally
    Tokens.Free;
  end;

  if SubPathCount = 0 then Exit;

  // Fill (even-odd across all sub-paths, independent fill is close enough)
  if HasFill then
  begin
    TotalPts := 0;
    SetLength(Counts, SubPathCount);
    for FJ := 0 to SubPathCount - 1 do
    begin
      Counts[FJ] := Length(SubPaths[FJ].Pts);
      Inc(TotalPts, Counts[FJ]);
    end;
    SetLength(AllPts, TotalPts);
    FK := 0;
    for FJ := 0 to SubPathCount - 1 do
    begin
      Move(SubPaths[FJ].Pts[0], AllPts[FK], Counts[FJ] * SizeOf(TPt));
      Inc(FK, Counts[FJ]);
    end;

    R.FillPolyPolygon(AllPts, Counts, FillC);
  end;

  // Stroke
  if HasStroke then
  begin
    for SJ := 0 to SubPathCount - 1 do
    begin
      if Length(SubPaths[SJ].Pts) >= 2 then
      begin
        for FJ := 0 to Length(SubPaths[SJ].Pts) - 2 do
          R.Line(SubPaths[SJ].Pts[FJ].X, SubPaths[SJ].Pts[FJ].Y,
                 SubPaths[SJ].Pts[FJ+1].X, SubPaths[SJ].Pts[FJ+1].Y,
                 StrokeC, StrokeW);
        if SubPaths[SJ].Closed then
          R.Line(SubPaths[SJ].Pts[High(SubPaths[SJ].Pts)].X,
                 SubPaths[SJ].Pts[High(SubPaths[SJ].Pts)].Y,
                 SubPaths[SJ].Pts[0].X, SubPaths[SJ].Pts[0].Y,
                 StrokeC, StrokeW);
      end;
    end;
  end;
end;

procedure RenderNode(ANode: TDOMNode; R: TRaster; const ParentState: TRenderState);
var
  N: string;
  X, Y, W, H: Double;
  CX, CY, Rr, RX, RY: Double;
  X1, Y1, X2, Y2: Double;
  Child: TDOMNode;
  State: TRenderState;
  LocalM: TMatrix2D;
  PX1, PY1, PX2, PY2: Integer;
  FillC, StrokeC: TColor32;
  StrokeW: Integer;
  HasFill, HasStroke: Boolean;
begin
  if ANode = nil then Exit;
  State := ParentState;

  LocalM := ParseTransform(GetAttr(ANode, 'transform', ''));
  State.CTM := MatMul(ParentState.CTM, LocalM);

  N := LowerCase(ANode.NodeName);

  if N = 'rect' then
  begin
    ApplyStyle(ANode, R, State, FillC, StrokeC, StrokeW, HasFill, HasStroke);
    X := StrToFloatSafe(GetAttr(ANode, 'x', '0'), 0);
    Y := StrToFloatSafe(GetAttr(ANode, 'y', '0'), 0);
    W := StrToFloatSafe(GetAttr(ANode, 'width', '0'), 0);
    H := StrToFloatSafe(GetAttr(ANode, 'height', '0'), 0);
    MapPoint(X,     Y,     State, PX1, PY1);
    MapPoint(X + W, Y + H, State, PX2, PY2);
    R.Rectangle(Min(PX1, PX2), Min(PY1, PY2), Max(PX1, PX2), Max(PY1, PY2),
      FillC, StrokeC, StrokeW, HasFill, HasStroke);
  end
  else if N = 'circle' then
  begin
    ApplyStyle(ANode, R, State, FillC, StrokeC, StrokeW, HasFill, HasStroke);
    CX := StrToFloatSafe(GetAttr(ANode, 'cx', '0'), 0);
    CY := StrToFloatSafe(GetAttr(ANode, 'cy', '0'), 0);
    Rr := StrToFloatSafe(GetAttr(ANode, 'r', '0'), 0);
    MapPoint(CX - Rr, CY - Rr, State, PX1, PY1);
    MapPoint(CX + Rr, CY + Rr, State, PX2, PY2);
    R.Ellipse(Min(PX1, PX2), Min(PY1, PY2), Max(PX1, PX2), Max(PY1, PY2),
      FillC, StrokeC, StrokeW, HasFill, HasStroke);
  end
  else if N = 'ellipse' then
  begin
    ApplyStyle(ANode, R, State, FillC, StrokeC, StrokeW, HasFill, HasStroke);
    CX := StrToFloatSafe(GetAttr(ANode, 'cx', '0'), 0);
    CY := StrToFloatSafe(GetAttr(ANode, 'cy', '0'), 0);
    RX := StrToFloatSafe(GetAttr(ANode, 'rx', '0'), 0);
    RY := StrToFloatSafe(GetAttr(ANode, 'ry', '0'), 0);
    MapPoint(CX - RX, CY - RY, State, PX1, PY1);
    MapPoint(CX + RX, CY + RY, State, PX2, PY2);
    R.Ellipse(Min(PX1, PX2), Min(PY1, PY2), Max(PX1, PX2), Max(PY1, PY2),
      FillC, StrokeC, StrokeW, HasFill, HasStroke);
  end
  else if N = 'line' then
  begin
    ApplyStyle(ANode, R, State, FillC, StrokeC, StrokeW, HasFill, HasStroke);
    X1 := StrToFloatSafe(GetAttr(ANode, 'x1', '0'), 0);
    Y1 := StrToFloatSafe(GetAttr(ANode, 'y1', '0'), 0);
    X2 := StrToFloatSafe(GetAttr(ANode, 'x2', '0'), 0);
    Y2 := StrToFloatSafe(GetAttr(ANode, 'y2', '0'), 0);
    MapPoint(X1, Y1, State, PX1, PY1);
    MapPoint(X2, Y2, State, PX2, PY2);
    if HasStroke then
      R.Line(PX1, PY1, PX2, PY2, StrokeC, StrokeW);
  end
  else if N = 'polyline' then
    DrawPolylineOrPolygon(ANode, R, State, False)
  else if N = 'polygon' then
    DrawPolylineOrPolygon(ANode, R, State, True)
  else if N = 'path' then
    DrawPath(ANode, R, State)
  else if (N = 'svg') or (N = 'g') then
  begin
    Child := ANode.FirstChild;
    while Child <> nil do
    begin
      if Child is TDOMElement then
        RenderNode(Child, R, State);
      Child := Child.NextSibling;
    end;
  end;
end;

function RenderSimpleSVGToRGBA(const ASVGText: string;
  ABitmapW, ABitmapH: Integer; out Pixels: PByte;
  out OutW, OutH: Integer): Boolean;
var
  SS: TStringStream;
  Doc: TXMLDocument;
  Root: TDOMNode;
  State: TRenderState;
  W, H: Integer;
  R: TRaster;
begin
  Result := False;
  Pixels := nil;
  OutW := 0;
  OutH := 0;

  SS := TStringStream.Create(ASVGText);
  Doc := nil;
  R := nil;
  try
    ReadXMLFile(Doc, SS);
    if Doc = nil then Exit;
    Root := Doc.DocumentElement;
    if (Root = nil) or (LowerCase(Root.NodeName) <> 'svg') then Exit;

    W := ParseIntSafe(GetAttr(Root, 'width', '0'), 0);
    H := ParseIntSafe(GetAttr(Root, 'height', '0'), 0);

    if GetAttr(Root, 'viewBox', '') <> '' then
      ParseViewBox(GetAttr(Root, 'viewBox', ''),
        State.ViewX, State.ViewY, State.ViewW, State.ViewH)
    else
    begin
      State.ViewX := 0;
      State.ViewY := 0;
      State.ViewW := W;
      State.ViewH := H;
    end;

    if ABitmapW <= 0 then ABitmapW := Max(W, 1);
    if ABitmapH <= 0 then ABitmapH := Max(H, 1);
    if State.ViewW <= 0 then State.ViewW := ABitmapW;
    if State.ViewH <= 0 then State.ViewH := ABitmapH;

    State.BitmapW := ABitmapW;
    State.BitmapH := ABitmapH;
    State.CTM := IdentityMatrix;

    R := TRaster.Create(ABitmapW, ABitmapH);
    //R.ClearWhite;
    R.ClearBlack;
    if CSSClassStyles <> nil then CSSClassStyles.Clear;
    CollectCSSStyles(Root);

    RenderNode(Root, R, State);

    Pixels := R.Buf;
    R.Buf := nil;          // transfer ownership
    OutW := ABitmapW;
    OutH := ABitmapH;
    Result := True;
  finally
    R.Free;
    Doc.Free;
    SS.Free;
  end;
end;

finalization
  CSSClassStyles.Free;

end.
