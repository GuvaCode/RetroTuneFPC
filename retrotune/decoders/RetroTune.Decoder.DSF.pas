unit RetroTune.Decoder.DSF;
{$mode Delphi}{$H+}
interface

implementation

uses
  SysUtils, Classes, ZStream, Math, System.IOUtils,
  Generics.Collections, RetroTune.Decoder, RetroTune.Binary,
  DC.AudioMachine;

type

  { TDSFDecoder }

  TDSFDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FMachine: TDSFAudio;
    FInfo: TTuneInfo;
    FPosition, FLimit, FFade: Int64;
  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

function CRC32(const Data: TBytes; Offset, Count: Integer): Cardinal;
var
  i, Bit: Integer;
begin
  RequireBytes(Data, Offset, Count);
  Result := $FFFFFFFF;
  for I := Offset to Offset + Count - 1 do
  begin
    Result := Result xor Data[I];
    for Bit := 0 to 7 do
      if Result and 1 <> 0 then
        Result := (Result shr 1) xor $EDB88320
      else
        Result := Result shr 1;
  end;
  Result := Result xor $FFFFFFFF;
end;

function Seconds(const S: string): Double;
var
  Parts: TArray<string>;
  i: Integer;
  N: Double;
begin
  Result := 0;
  Parts := S.Split([':']);
  if Length(Parts) > 3 then
    raise EArgumentException.Create('Invalid PSF duration');
  for i := 0 to High(Parts) do
  begin
    if not TryStrToFloat(Parts[i], N, TFormatSettings.Invariant)
      or IsNan(N) or IsInfinite(N) or (N < 0) then
      raise EArgumentException.Create('Invalid PSF duration');
    Result := Result * 60 + N;
  end;
  if Result > 86400 then
    raise EArgumentException.Create('PSF duration exceeds one day');
end;

function ReadPSF(const Data: TBytes; out Tags: string): TBytes;
var
  Reserved, PackedSize: Cardinal;
  Offset: Integer;
  Stream: TBytesStream;
  Z: TDecompressionStream;
  Output: TMemoryStream;
  Buffer: array[0..8191] of Byte;
  Count: Integer;
  Address: Cardinal;
  Size: Integer;
begin
  Result := nil;
  Tags := '';
  RequireBytes(Data, 0, 16);
  if (TEncoding.ASCII.GetString(Data, 0, 3) <> 'PSF') or (Data[3] <> $12) then
    raise EArgumentException.Create('Invalid DSF header');
  Reserved := LE32(Data, 4);
  PackedSize := LE32(Data, 8);
  if (Reserved > Cardinal(Length(Data) - 16)) or (PackedSize > Cardinal(Length(Data) - 16) - Reserved) then
    raise EArgumentException.Create('Truncated DSF sections');
  Offset := 16 + Integer(Reserved);
  if CRC32(Data, Offset, Integer(PackedSize)) <> LE32(Data, 12) then
    raise EArgumentException.Create('Invalid DSF checksum');
  Stream := TBytesStream.Create(Copy(Data, Offset, Integer(PackedSize)));
  try
    Z := TDecompressionStream.Create(Stream);
    try
      Output := TMemoryStream.Create;
      try
        FillChar(Buffer, SizeOf(Buffer), 0);
        while True do
        begin
          Count := Z.Read(Buffer, Length(Buffer));
          if Count = 0 then
            Break;
          if Output.Size > $800004 - Count then
            raise EArgumentException.Create('DSF program exceeds 8 MiB');
          Output.WriteBuffer(Buffer, Count);
        end;
        SetLength(Result, Output.Size);
        Output.Position := 0;
        if Length(Result) > 0 then
          Output.ReadBuffer(Result[0], Length(Result));
      finally
        Output.Free;
      end;
    finally
      Z.Free;
    end;
  finally
    Stream.Free;
  end;
  RequireBytes(Result, 0, 4);
  Address := LE32(Result, 0);
  Size := Length(Result) - 4;
  if (Address > $800000) or (Cardinal(Size) > $800000 - Address) then
    raise EArgumentException.Create('DSF program address');
  Offset := Offset + Integer(PackedSize);
  Tags := '';
  if Offset < Length(Data) then
  begin
    RequireBytes(Data, Offset, 5);
    if TEncoding.ASCII.GetString(Data, Offset, 5) <> '[TAG]' then
      raise EArgumentException.Create('Invalid DSF tag header');
    Tags := string(TEncoding.UTF8.GetString(Data, Offset + 5, Length(Data) - Offset - 5));
  end;
end;

function ResolveDSF(const Path: string; const Data: TBytes): TBytes;
var
  Active: TList<string>;
  Image: TBytes;
  Highest, Files: Integer;
  RootTags: string;

  function LibraryIndex(const Key: string): Integer;
  begin
    Result := 0;
    if Key = '_lib' then
      Exit(1);
    if Key.StartsWith('_lib') and not TryStrToInt(Key.Substring(4), Result) then
      raise EArgumentException.Create('Invalid DSF library tag');
    if Key.StartsWith('_lib') and ((Result < 2) or (Result > 32)) then
      raise EArgumentException.Create('DSF library index must be 2..32');
  end;

  procedure Load(const Name: string; const Bytes: TBytes; Depth: Integer);
  var
    Libs: array[1..32] of string;
    Full: string;
    S: string;
    Tags: string;
    ProgramData: TBytes;
    Line: string;
    Eq: Integer;
    N, I: Integer;
    Address, Size: Integer;
    LibPath: string;
    Input: TFileStream;
    LibData: TBytes;
  begin
    if (Depth >= 16) or (Files >= 128) then
      raise EArgumentException.Create('DSF library limit');
    Full := TPath.GetFullPath(Name);
    for S in Active do
      if SameText(S, Full) then
        raise EArgumentException.Create('Cyclic DSF libraries');
    Active.Add(Full);
    Inc(Files);
    try
      ProgramData := ReadPSF(Bytes, Tags);
      if Depth = 0 then
        RootTags := Tags;
      for Line in Tags.Split([#10]) do
      begin
        Eq := Line.IndexOf('=');
        if Eq < 1 then
          Continue;
        N := LibraryIndex(LowerCase(Line.Substring(0, Eq).Trim));
        if N > 0 then
          Libs[N] := Line.Substring(Eq + 1).Trim;
      end;
      for N := 1 to 32 do
      begin
        if N = 2 then
        begin
          Address := Integer(LE32(ProgramData, 0));
          Size := Length(ProgramData) - 4;
          Highest := Max(Highest, Address + Size);
          for I := 0 to Size - 1 do
            Image[Address + I] := ProgramData[4 + I];
        end;
        if Libs[N] = '' then
          Continue;
        LibPath := TPath.GetFullPath(TPath.Combine(ExtractFilePath(Full), Libs[N]));
        Input := TFileStream.Create(LibPath, fmOpenRead or fmShareDenyWrite);
        LibData := nil;
        try
          if Input.Size > 16 * 1024 * 1024 then
            raise EArgumentException.Create('DSF library exceeds 16 MiB');
          SetLength(LibData, Input.Size);
          if Length(LibData) > 0 then
            Input.ReadBuffer(LibData[0], Length(LibData));
        finally
          Input.Free;
        end;
        Load(LibPath, LibData, Depth + 1);
      end;
    finally
      Active.Delete(Active.Count - 1);
    end;
  end;

var
  ProgramData: TBytes;
  Output: TMemoryStream;
  Compressed: TBytes;
  Z: TCompressionStream;
  Tags: string;
  Line: string;
  Eq: Integer;
  TagBytes: TBytes;
  Sum: Cardinal;
  I: Integer;
begin
  Result := nil;
  ProgramData := nil;
  Compressed := nil;
  TagBytes := nil;
  Image := nil;
  Active := TList<string>.Create;
  Highest := 0;
  Files := 0;
  SetLength(Image, $800000);
  try
    Load(Path, Data, 0);
  finally
    Active.Free;
  end;
  // Preserve an immutable, self-contained image for playback, reset and WAV export.
  SetLength(ProgramData, Highest + 4);
  for I := 0 to Highest - 1 do
    ProgramData[4 + I] := Image[I];
  Output := TMemoryStream.Create;
  try
    Z := TCompressionStream.Create(clDefault, Output);
    try
      if Length(ProgramData) > 0 then
        Z.WriteBuffer(ProgramData[0], Length(ProgramData));
    finally
      Z.Free;
    end;
    SetLength(Compressed, Output.Size);
    Output.Position := 0;
    if Length(Compressed) > 0 then
      Output.ReadBuffer(Compressed[0], Length(Compressed));
  finally
    Output.Free;
  end;
  Tags := '[TAG]';
  for Line in RootTags.Split([#10]) do
  begin
    Eq := Line.IndexOf('=');
    if Eq < 1 then
      Continue;
    if LibraryIndex(LowerCase(Line.Substring(0, Eq).Trim)) = 0 then
      Tags := Tags + Line + #10;
  end;
  TagBytes := TEncoding.UTF8.GetBytes(Tags);
  SetLength(Result, 16 + Length(Compressed) + Length(TagBytes));
  Result[0] := Ord('P');
  Result[1] := Ord('S');
  Result[2] := Ord('F');
  Result[3] := $12;
  Sum := CRC32(Compressed, 0, Length(Compressed));
  for I := 0 to 3 do
  begin
    Result[8 + I] := (Length(Compressed) shr (I * 8)) and 255;
    Result[12 + I] := (Sum shr (I * 8)) and 255;
  end;
  for I := 0 to High(Compressed) do
    Result[16 + I] := Compressed[I];
  for I := 0 to High(TagBytes) do
    Result[16 + Length(Compressed) + I] := TagBytes[I];
end;

constructor TDSFDecoder.Create(const Data: TBytes);
var
  Tags: string;
  Image: TBytes;
  Address, Size, I: Integer;
  ProgramImage: TBytes;
  Duration: Double;
  Fade: Double;
  Line: string;
  Eq, N: Integer;
  Key, Value: string;
begin
  inherited Create;
  ProgramImage := nil;
  Image := ReadPSF(Data, Tags);
  Address := Integer(LE32(Image, 0));
  Size := Length(Image) - 4;
  SetLength(ProgramImage, Address + Size);
  for I := 0 to Size - 1 do
    ProgramImage[Address + I] := Image[4 + I];
  FInfo.FormatName := 'DSF';
  FInfo.Details := 'Dreamcast / ARM7DI / AICA';
  FInfo.TrackCount := 1;
  FInfo.SampleRate := 44100;
  FInfo.Channels := 2;
  FInfo.TrackDurations := [-1];
  FLimit := -1;
  FFade := 0;
  if Tags <> '' then
  begin
    Duration := -1;
    Fade := 0.0;
    for Line in Tags.Split([#10]) do
    begin
      Eq := Line.IndexOf('=');
      if Eq < 1 then
        Continue;
      Key := LowerCase(Line.Substring(0, Eq).Trim);
      Value := Line.Substring(Eq + 1).Trim;
      if Key.StartsWith('_lib') then
        raise EArgumentException.Create('DSF library needs file context');
      if Key = 'title' then
        FInfo.Title := Value
      else if Key = 'artist' then
        FInfo.Artist := Value
      else if Key = 'copyright' then
        FInfo.CopyrightText := Value
      else if Key = 'length' then
        Duration := Seconds(Value)
      else if Key = 'fade' then
        Fade := Seconds(Value);
      N := Length(FInfo.Metadata);
      SetLength(FInfo.Metadata, N + 1);
      FInfo.Metadata[N].Name := Key;
      FInfo.Metadata[N].Value := Value;
    end;
    if Duration >= 0 then
    begin
      FLimit := Round((Duration + Fade) * 44100);
      FFade := Round(Fade * 44100);
      FInfo.TrackDurations := [(Duration + Fade)];
    end;
  end;
  FMachine := TDSFAudio.Create(ProgramImage);
end;

destructor TDSFDecoder.Destroy;
begin
  FMachine.Free;
  inherited;
end;

function TDSFDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TDSFDecoder.SelectTrack(Index: Integer);
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('DSF track');
  FMachine.Reset;
  FPosition := 0;
end;

function TDSFDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var
  L, R: SmallInt;
  Gain: Double;
begin
  ValidateRender(Length(Samples), Frames, 2);
  Result := 0;
  while (Result < Frames) and ((FLimit < 0) or (FPosition < FLimit)) do
  begin
    FMachine.Sample(L, R);
    Gain := 1.0;
    if (FLimit >= 0) and (FFade > 0) and (FPosition > FLimit - FFade) then
      Gain := (FLimit - FPosition) / FFade;
    Samples[Result * 2] := Round(L * Gain);
    Samples[Result * 2 + 1] := Round(R * Gain);
    Inc(Result);
    Inc(FPosition);
  end;
end;

function TDSFDecoder.SeekTo(Seconds: Double): Double;
begin
  Result := DefaultSeekTo(Self, Seconds);
end;

function OpenDSF(const Data: TBytes): ITuneDecoder;
begin
  Result := TDSFDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.dsf', 'Dreamcast Sound Format', OpenDSF);
  TTuneDecoders.RegisterFormat('.minidsf', 'Dreamcast Sound Format (shared libraries)', OpenDSF);
  TTuneDecoders.RegisterDataLoader('.dsf', ResolveDSF);
  TTuneDecoders.RegisterDataLoader('.minidsf', ResolveDSF);

end.
