unit font_tool;

{$mode ObjFPC}{$H+}
{$codepage utf8}
{$R fonts.res}

interface

uses
   {$IFDEF WINDOWS}Windows,{$ENDIF}  Classes, SysUtils, raylib;

procedure LoadFontWithPreset(var font: TFont; const fontPath: PChar; fontSize, preset: Integer);
//function EnumRes(ModuleHandle: TFPResourceHMODULE; ResourceType, ResourceName: PAnsiChar; lParam: PtrInt): LongBool; stdcall;
implementation

const
  RES_NAME = 'CHAKRAPETCH-REGULAR';


function EnumRes(ModuleHandle: TFPResourceHMODULE; ResourceType, ResourceName: PAnsiChar; lParam: PtrInt): LongBool; stdcall;
begin
  WriteLn('RES FOUND: type=', ResourceType, ' name=', ResourceName);
  Result := True;
end;

procedure LoadFontWithRanges(var font: TFont; const fontPath: PChar;
  ranges: array of Integer; fontSize: Integer);
var
  i, j, totalCodepoints, currentIdx: Integer;
  codepoints: PInteger;
  ResStream: TResourceStream;
  FontData: PByte;
  DataSize: Integer;
  FileExt: string;
begin
  if font.texture.id <> 0 then
    UnloadFont(font);

  FileExt := LowerCase(ExtractFileExt(string(fontPath)));
  if FileExt = '' then
    FileExt := '.otf';

  // --- Попытка загрузить шрифт из встроенных ресурсов ---
  try   // ResS1 := TResourceStream.Create(hInstance, 'ROBOTO_BLACK', RT_RCDATA);
    ResStream := TResourceStream.Create(HInstance, RES_NAME, RT_RCDATA);
  except
    on E: Exception do
    begin
    //  WriteLn('RES ERROR: ', E.ClassName, ': ', E.Message);
      ResStream := nil;
    end;
  end;

  if ResStream <> nil then
  try
    FontData := ResStream.Memory;
    DataSize := ResStream.Size;
   // WriteLn('RES OK: ', RES_NAME, ', size=', DataSize, ', ext=', FileExt);

    totalCodepoints := 0;
    i := 0;
    while i < Length(ranges) do
    begin
      totalCodepoints := totalCodepoints + (ranges[i + 1] - ranges[i] + 1);
      Inc(i, 2);
    end;

    if totalCodepoints = 0 then
      font := LoadFontFromMemory(PAnsiChar(FileExt), FontData, DataSize, fontSize, nil, 0)
    else
    begin
      GetMem(codepoints, totalCodepoints * SizeOf(Integer));
      try
        currentIdx := 0;
        i := 0;
        while i < Length(ranges) do
        begin
          for j := ranges[i] to ranges[i + 1] do
          begin
            codepoints[currentIdx] := j;
            Inc(currentIdx);
          end;
          Inc(i, 2);
        end;
        font := LoadFontFromMemory(PAnsiChar(FileExt), FontData, DataSize,
          fontSize, codepoints, totalCodepoints);
      finally
        FreeMem(codepoints);
      end;
    end;

    if font.texture.id = 0 then
    begin
     // WriteLn('WARNING: LoadFontFromMemory failed, using default font.');
      font := GetFontDefault();
    end;
    Exit;
  finally
    ResStream.Free;
  end;

  // --- Fallback: загрузка с диска ---
 /// WriteLn('RES NOT FOUND, fallback to disk: ', string(fontPath));
  font := LoadFont(fontPath);
  if font.texture.id = 0 then
    font := GetFontDefault();
end;

procedure LoadFontWithPreset(var font: TFont; const fontPath: PChar;
  fontSize, preset: Integer);
var
  ranges: array of Integer;
begin
  SetLength(ranges, 0);

  case preset of
    0:
      begin
        if font.texture.id <> 0 then UnloadFont(font);
        font := LoadFont(fontPath);
        if font.texture.id = 0 then font := GetFontDefault();
        Exit;
      end;
    1: // Latin Extended
      begin
        SetLength(ranges, 4);
        ranges[0] := $0020; ranges[1] := $007E;
        ranges[2] := $00C0; ranges[3] := $024F;
      end;
    2: // Greek
      begin
        SetLength(ranges, 6);
        ranges[0] := $0020; ranges[1] := $007E;
        ranges[2] := $0370; ranges[3] := $03FF;
        ranges[4] := $1F00; ranges[5] := $1FFF;
      end;
    3: // Cyrillic + ASCII
      begin
        SetLength(ranges, 10);
        ranges[0] := $0020; ranges[1] := $007E;
        ranges[2] := $0400; ranges[3] := $04FF;
        ranges[4] := $0500; ranges[5] := $052F;
        ranges[6] := $2DE0; ranges[7] := $2DFF;
        ranges[8] := $A640; ranges[9] := $A69F;
      end;
    4: // CJK
      begin
        SetLength(ranges, 20);
        ranges[0]  := $0020; ranges[1]  := $007E;
        ranges[2]  := $4E00; ranges[3]  := $9FFF;
        ranges[4]  := $3400; ranges[5]  := $4DBF;
        ranges[6]  := $3000; ranges[7]  := $303F;
        ranges[8]  := $3040; ranges[9]  := $309F;
        ranges[10] := $30A0; ranges[11] := $30FF;
        ranges[12] := $31F0; ranges[13] := $31FF;
        ranges[14] := $FF00; ranges[15] := $FFEF;
        ranges[16] := $AC00; ranges[17] := $D7AF;
        ranges[18] := $1100; ranges[19] := $11FF;
      end;
  end;

  LoadFontWithRanges(font, fontPath, ranges, fontSize);
end;

end.
