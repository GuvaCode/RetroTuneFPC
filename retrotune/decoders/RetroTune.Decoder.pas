unit RetroTune.Decoder;

{$mode Delphi}{$H+}

interface

uses
  SysUtils, Generics.Collections;

type
  TTuneMetadataField = record
    Name, Value: string;
  end;

  TTuneInfo = record
    Title, Artist, CopyrightText, FormatName, Details: string;
    TrackCount, DefaultTrack, SampleRate, Channels: Integer;
    TrackNames: TArray<string>;
    TrackDurations: TArray<Double>;
    Metadata: TArray<TTuneMetadataField>;
  end;

  ITuneDecoder = interface
    ['{B678AC92-52F7-49E6-8CA2-DB39B96BD14E}']
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

  TTuneDataLoader = function(const Path: string; const Data: TBytes): TBytes;
  TTuneDecoderFactory = function(const Data: TBytes): ITuneDecoder;

  TTuneFormatInfo = record
    Extension, Description: string;
  end;

  TTuneDecoderRegistration = record
    Extension, Description: string;
    Factory: TTuneDecoderFactory;
    DataLoader: TTuneDataLoader;
  end;

  TTuneDecoders = class
  private
    class var
      FFormats: TList<TTuneDecoderRegistration>;
    class procedure CheckDataSize(Size: Int64; const Extension: string); static;
  public
    class constructor Create;
    class destructor Destroy;

    class procedure RegisterFormat(const Extension, Description: string; Factory: TTuneDecoderFactory);
    class procedure RegisterDataLoader(const Extension: string; Loader: TTuneDataLoader);

    class function ReadData(const Path: string): TBytes;

    class function GetEffectiveExtension(const Path: string): string; static; // для проверки riff контеинера на мп3 и если еще какие траблы по сигнатуре придеься определять
    class function Open(const Path: string): ITuneDecoder;

    class function OpenData(const Data: TBytes; const Extension: string): ITuneDecoder;
    class function DialogFilter: string;
    class function SupportedFormats: TArray<TTuneFormatInfo>;
  end;

procedure ValidateSeekSeconds(Seconds: Double);
function DefaultSeekTo(const Decoder: ITuneDecoder; Seconds: Double): Double;
procedure ValidateRender(Available, Frames, Channels: Integer);
function ExtractFileSignatureExt(const AFileName: string): string;

implementation

uses
  System.IOUtils, Classes, Generics.Defaults, Math;

const
  MaxSeekSeconds = 86400.0;

threadvar
  DecoderDepth: Integer;

procedure ValidateSeekSeconds(Seconds: Double);
begin
  if IsNan(Seconds) or IsInfinite(Seconds) or
     (Seconds < 0) or (Seconds > MaxSeekSeconds) then
    raise EArgumentOutOfRangeException.Create('Invalid playback position');
end;

function DefaultSeekTo(const Decoder: ITuneDecoder; Seconds: Double): Double;
var
  Info: TTuneInfo;
  Buf: TArray<SmallInt>;
  Target, Done: Int64;
  Frames, Count: Integer;
begin
  if Decoder = nil then
    raise EArgumentNilException.Create('Decoder is required');
  ValidateSeekSeconds(Seconds);
  Info := Decoder.GetInfo;
  if (Info.SampleRate <= 0) or (Info.Channels <= 0) then
    raise EInvalidOpException.Create('Decoder has invalid stream format');

  Frames := 4096;
  SetLength(Buf, Frames * Info.Channels);
  Target := Round(Seconds * Info.SampleRate);
  Done := 0;
  while Done < Target do
  begin
    if Target - Done < Frames then
      Frames := Integer(Target - Done);
    Count := Decoder.Render(Buf, Frames);
    if (Count < 0) or (Count > Frames) then
      raise EInvalidOpException.Create('Decoder returned an invalid frame count during seek');
    if Count = 0 then
      Break;
    Inc(Done, Count);
    Frames := 4096;
  end;
  Result := Done / Info.SampleRate;
end;

procedure ValidateRender(Available, Frames, Channels: Integer);
begin
  if (Frames < 0) or (Frames > 4096) or (Channels < 1) or (Frames > Available div Channels) then
    raise EArgumentOutOfRangeException.Create('Invalid PCM frame count (maximum 4096)');
end;

function ExtractFileSignatureExt(const AFileName: string): string;
var
  Stream: TFileStream;
  Header: array[0..255] of Byte;
  BytesRead: Integer;
  i: Integer;
  FormatTag: Word;
begin
  Result := '';

  if not FileExists(AFileName) then
    Exit;

  try
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
    try
      BytesRead := Stream.Read(Header, SizeOf(Header));
      if BytesRead < 12 then
        Exit;

      // 1. MP3: ID3v2 или сырой MPEG frame
      if (Header[0] = Ord('I')) and (Header[1] = Ord('D')) and (Header[2] = Ord('3')) then
        Exit('mp3');

      if (Header[0] = $FF) and ((Header[1] and $E0) = $E0) then
        Exit('mp3');

      // 2. RIFF WAVE
      if (Header[0] = Ord('R')) and (Header[1] = Ord('I')) and
         (Header[2] = Ord('F')) and (Header[3] = Ord('F')) and
         (Header[8] = Ord('W')) and (Header[9] = Ord('A')) and
         (Header[10] = Ord('V')) and (Header[11] = Ord('E')) then
      begin
        for i := 12 to BytesRead - 8 do
        begin
          if (Header[i] = Ord('f')) and (Header[i+1] = Ord('m')) and
             (Header[i+2] = Ord('t')) and (Header[i+3] = Ord(' ')) then
          begin
            FormatTag := Header[i+8] or (Header[i+9] shl 8);
            if FormatTag = $0055 then
              Exit('mp3')
            else
              Exit('wav');
          end;
        end;
        Exit('wav');
      end;
    finally
      Stream.Free;
    end;
  except
    Result := '';
  end;
end;

class constructor TTuneDecoders.Create;
begin
  FFormats := TList<TTuneDecoderRegistration>.Create;
end;

class destructor TTuneDecoders.Destroy;
begin
  FFormats.Free;
end;

class procedure TTuneDecoders.RegisterFormat(const Extension, Description: string; Factory: TTuneDecoderFactory);
var
  Entry: TTuneDecoderRegistration;
begin
  if (Extension = '') or (Extension[1] <> '.') or not Assigned(Factory) then
    raise EArgumentException.Create('Invalid decoder registration');
  for Entry in FFormats do
    if SameText(Entry.Extension, Extension) then
      raise EArgumentException.Create('Decoder already registered: ' + Extension);
  Entry.DataLoader := nil;
  Entry.Extension := LowerCase(Extension);
  Entry.Description := Description;
  Entry.Factory := Factory;
  FFormats.Add(Entry);
end;

class procedure TTuneDecoders.RegisterDataLoader(const Extension: string; Loader: TTuneDataLoader);
var
  I: Integer;
  Entry: TTuneDecoderRegistration;
begin
  if not Assigned(Loader) then
    raise EArgumentException.Create('Invalid music data loader');
  for I := 0 to FFormats.Count - 1 do
    if SameText(Extension, FFormats[I].Extension) then
    begin
      Entry := FFormats[I];
      Entry.DataLoader := Loader;
      FFormats[I] := Entry;
      Exit;
    end;
  raise EArgumentException.Create('Register the decoder before its data loader');
end;

class procedure TTuneDecoders.CheckDataSize(Size: Int64; const Extension: string);
begin
  if SameText(Extension, '.wav') then
  begin
    if Size > 512 * 1024 * 1024 then
      raise EArgumentException.Create('WAV file exceeds the 512 MiB limit');
  end
  else if SameText(Extension, '.flac') then
  begin
    if Size > 1024 * 1024 * 1024 then
      raise EArgumentException.Create('FLAC file exceeds the 1 GiB limit');
  end
  else if SameText(Extension, '.cue') then
  begin
    if Size > 1024 * 1024 * 1024 then
      raise EArgumentException.Create('CUE file exceeds the 1 GiB limit');
  end
  else if SameText(Extension, '.mp3') then
  begin
    if Size > 1024 * 1024 * 1024 then
      raise EArgumentException.Create('MP3 file exceeds the 1 GiB limit');
  end
  else if Size > 16 * 1024 * 1024 then
    raise EArgumentException.Create('Music file exceeds the 16 MiB limit');
end;

class function TTuneDecoders.GetEffectiveExtension(const Path: string): string;
var
  SigExt: string;
begin
  SigExt := ExtractFileSignatureExt(Path);

  if SigExt <> '' then
  begin
    if SigExt[1] <> '.' then
      Result := '.' + SigExt
    else
      Result := SigExt;
  end
  else
    Result := ExtractFileExt(Path);
end;

class function TTuneDecoders.ReadData(const Path: string): TBytes;
var
  Input: TFileStream;
  Entry: TTuneDecoderRegistration;
  EffectiveExt: string;
begin
  EffectiveExt := GetEffectiveExtension(Path);

  Input := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    CheckDataSize(Input.Size, EffectiveExt);
    SetLength(Result, Integer(Input.Size));
    if Length(Result) > 0 then
      Input.ReadBuffer(Result[0], Length(Result));
  finally
    Input.Free;
  end;

  for Entry in FFormats do
    if SameText(EffectiveExt, Entry.Extension) and Assigned(Entry.DataLoader) then
    begin
      Result := Entry.DataLoader(Path, Result);
      CheckDataSize(Length(Result), EffectiveExt);
      Break;
    end;
end;

class function TTuneDecoders.Open(const Path: string): ITuneDecoder;
begin
  Result := OpenData(ReadData(Path), GetEffectiveExtension(Path));
end;

class function TTuneDecoders.OpenData(const Data: TBytes; const Extension: string): ITuneDecoder;
var
  Entry: TTuneDecoderRegistration;
begin
  for Entry in FFormats do
    if SameText(Extension, Entry.Extension) then
    begin
      CheckDataSize(Length(Data), Extension);
      if DecoderDepth >= 8 then
        raise EArgumentException.Create('Music containers are nested too deeply');
      Inc(DecoderDepth);
      try
        Result := Entry.Factory(Data);
      finally
        Dec(DecoderDepth);
      end;
      Exit;
    end;
  raise EArgumentException.Create('Unsupported music format: ' + Extension);
end;

class function TTuneDecoders.SupportedFormats: TArray<TTuneFormatInfo>;
var
  I: Integer;
begin
  SetLength(Result, FFormats.Count);
  for I := 0 to FFormats.Count - 1 do
  begin
    Result[I].Extension := FFormats[I].Extension;
    Result[I].Description := FFormats[I].Description;
  end;
  TArrayHelper<TTuneFormatInfo>.Sort(Result, TComparer<TTuneFormatInfo>.Construct(
    function(const Left, Right: TTuneFormatInfo): Integer
    begin
      Result := CompareStr(Left.Extension, Right.Extension);
    end));
end;

class function TTuneDecoders.DialogFilter: string;
var
  Entry: TTuneDecoderRegistration;
  Patterns: string;
begin
  Patterns := '';
  for Entry in FFormats do
  begin
    if Patterns <> '' then
      Patterns := Patterns + ';';
    Patterns := Patterns + '*' + Entry.Extension;
  end;
  Result := 'Supported formats|' + Patterns;
  for Entry in FFormats do
  begin
    if Result <> '' then
      Result := Result + '|';
    Result := Result + Entry.Description + ' (*' + Entry.Extension + ')|*' + Entry.Extension;
  end;
end;

end.
