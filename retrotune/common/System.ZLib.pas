unit System.ZLib;

{$mode objfpc}{$H+}
{$modeswitch advancedrecords}

interface

uses
  Classes, SysUtils, zlib;

type
  TZCompressionLevel = (zcNone, zcFastest, zcDefault, zcMax);

  EZCompressionError = class(Exception);
  EZDecompressionError = class(Exception);

  TCustomZStream = class(TStream)
  private
    FStream: TStream;
    FZStream: z_stream;
    FBuffer: array[0..8191] of Byte;
    FOnProgress: TNotifyEvent;
  protected
    procedure Progress(Sender: TObject);
    property OnProgress: TNotifyEvent read FOnProgress write FOnProgress;
  public
    constructor Create(Stream: TStream);
    destructor Destroy; override;
  end;

  TZCompressionStream = class(TCustomZStream)
  private
    FLevel: TZCompressionLevel;
  public
    constructor Create(Dest: TStream; Level: TZCompressionLevel = zcDefault);
    destructor Destroy; override;
    function Read(var Buffer; Count: Longint): Longint; override;
    function Write(const Buffer; Count: Longint): Longint; override;
    function Seek(Offset: Longint; Origin: Word): Longint; override;
  end;

  TZDecompressionStream = class(TCustomZStream)
  public
    constructor Create(Source: TStream);
    destructor Destroy; override;
    function Read(var Buffer; Count: Longint): Longint; override;
    function Write(const Buffer; Count: Longint): Longint; override;
    function Seek(Offset: Longint; Origin: Word): Longint; override;
  end;

procedure ZCompress(const InBuffer: Pointer; InSize: Integer;
  out OutBuffer: Pointer; out OutSize: Integer;
  Level: TZCompressionLevel = zcDefault);
procedure ZDecompress(const InBuffer: Pointer; InSize: Integer;
  out OutBuffer: Pointer; out OutSize: Integer);

procedure ZCompressStream(InStream, OutStream: TStream; Level: TZCompressionLevel = zcDefault);
procedure ZDecompressStream(InStream, OutStream: TStream);

implementation

function ZLevelToZLibLevel(Level: TZCompressionLevel): Integer;
begin
  case Level of
    zcNone:    Result := Z_NO_COMPRESSION;
    zcFastest: Result := Z_BEST_SPEED;
    zcDefault: Result := Z_DEFAULT_COMPRESSION;
    zcMax:     Result := Z_BEST_COMPRESSION;
  else
    Result := Z_DEFAULT_COMPRESSION;
  end;
end;

{ TCustomZStream }

constructor TCustomZStream.Create(Stream: TStream);
begin
  inherited Create;
  FStream := Stream;
  FillChar(FZStream, SizeOf(FZStream), 0);
end;

destructor TCustomZStream.Destroy;
begin
  FStream := nil;
  inherited Destroy;
end;

procedure TCustomZStream.Progress(Sender: TObject);
begin
  if Assigned(FOnProgress) then
    FOnProgress(Self);
end;

{ TZCompressionStream }

constructor TZCompressionStream.Create(Dest: TStream; Level: TZCompressionLevel);
begin
  inherited Create(Dest);
  FLevel := Level;
  FZStream.next_out := @FBuffer[0];
  FZStream.avail_out := SizeOf(FBuffer);

  if deflateInit(FZStream, ZLevelToZLibLevel(Level)) <> Z_OK then
    raise EZCompressionError.Create('deflateInit failed');
end;

destructor TZCompressionStream.Destroy;
var
  Ret: Integer;
begin
  if FZStream.next_in <> nil then
  begin
    FZStream.next_in := nil;
    FZStream.avail_in := 0;

    repeat
      Ret := deflate(FZStream, Z_FINISH);
      if Ret = Z_STREAM_END then
        Break;
      if Ret <> Z_OK then
        raise EZCompressionError.Create('compression finalization failed');

      if FZStream.avail_out < SizeOf(FBuffer) then
      begin
        FStream.Write(FBuffer[0], SizeOf(FBuffer) - FZStream.avail_out);
        FZStream.next_out := @FBuffer[0];
        FZStream.avail_out := SizeOf(FBuffer);
      end;
    until False;

    deflateEnd(FZStream);
  end;
  inherited Destroy;
end;

function TZCompressionStream.Read(var Buffer; Count: Longint): Longint;
begin
  raise EZCompressionError.Create('read not supported on compression stream');
end;

function TZCompressionStream.Write(const Buffer; Count: Longint): Longint;
var
  Ret: Integer;
begin
  FZStream.next_in := @Buffer;
  FZStream.avail_in := Count;

  while FZStream.avail_in > 0 do
  begin
    Ret := deflate(FZStream, Z_NO_FLUSH);
    if Ret <> Z_OK then
      raise EZCompressionError.Create('compression failed: ' + IntToStr(Ret));

    if FZStream.avail_out < SizeOf(FBuffer) then
    begin
      FStream.Write(FBuffer[0], SizeOf(FBuffer) - FZStream.avail_out);
      FZStream.next_out := @FBuffer[0];
      FZStream.avail_out := SizeOf(FBuffer);
    end;
  end;

  Result := Count;
  Progress(Self);
end;

function TZCompressionStream.Seek(Offset: Longint; Origin: Word): Longint;
begin
  if (Offset = 0) and (Origin = soFromCurrent) then
    Result := FZStream.total_in
  else
    raise EZCompressionError.Create('seek not supported on compression stream');
end;

{ TZDecompressionStream }

constructor TZDecompressionStream.Create(Source: TStream);
begin
  inherited Create(Source);
  if inflateInit(FZStream) <> Z_OK then
    raise EZDecompressionError.Create('inflateInit failed');
end;

destructor TZDecompressionStream.Destroy;
begin
  inflateEnd(FZStream);
  inherited Destroy;
end;

function TZDecompressionStream.Read(var Buffer; Count: Longint): Longint;
var
  BytesRead: Longint;
  Ret: Integer;
begin
  FZStream.next_out := @Buffer;
  FZStream.avail_out := Count;

  while FZStream.avail_out > 0 do
  begin
    if FZStream.avail_in = 0 then
    begin
      BytesRead := FStream.Read(FBuffer[0], SizeOf(FBuffer));
      if BytesRead = 0 then
        Break;
      FZStream.next_in := @FBuffer[0];
      FZStream.avail_in := BytesRead;
    end;

    Ret := inflate(FZStream, Z_NO_FLUSH);
    case Ret of
      Z_OK, Z_STREAM_END: ;
      Z_BUF_ERROR: Break;
    else
      raise EZDecompressionError.Create('decompression failed: ' + IntToStr(Ret));
    end;
  end;

  Result := Count - FZStream.avail_out;
  Progress(Self);
end;

function TZDecompressionStream.Write(const Buffer; Count: Longint): Longint;
begin
  raise EZDecompressionError.Create('write not supported on decompression stream');
end;

function TZDecompressionStream.Seek(Offset: Longint; Origin: Word): Longint;
begin
  if (Offset = 0) and (Origin = soFromCurrent) then
    Result := FZStream.total_out
  else
    raise EZDecompressionError.Create('seek not supported on decompression stream');
end;

{ Global buffer functions }

procedure ZCompress(const InBuffer: Pointer; InSize: Integer;
  out OutBuffer: Pointer; out OutSize: Integer; Level: TZCompressionLevel);
var
  strm: z_stream;
  BufSize: Integer;
  Ret: Integer;
begin
  OutBuffer := nil;
  OutSize := 0;
  if InSize = 0 then
    Exit;

  FillChar(strm, SizeOf(strm), 0);
  strm.next_in := pBytef(InBuffer);
  strm.avail_in := InSize;

  BufSize := InSize + (InSize div 10) + 1024;
  GetMem(OutBuffer, BufSize);
  strm.next_out := pBytef(OutBuffer);
  strm.avail_out := BufSize;

  if deflateInit(strm, ZLevelToZLibLevel(Level)) <> Z_OK then
  begin
    FreeMem(OutBuffer);
    OutBuffer := nil;
    raise EZCompressionError.Create('deflateInit failed');
  end;

  try
    repeat
      Ret := deflate(strm, Z_FINISH);
      if Ret = Z_STREAM_END then
        Break;
      if Ret <> Z_OK then
        raise EZCompressionError.Create('compression failed: ' + IntToStr(Ret));

      BufSize := BufSize * 2;
      ReallocMem(OutBuffer, BufSize);
      strm.next_out := pBytef(PByte(OutBuffer) + strm.total_out);
      strm.avail_out := BufSize - strm.total_out;
    until False;

    OutSize := strm.total_out;
  finally
    deflateEnd(strm);
  end;
end;

procedure ZDecompress(const InBuffer: Pointer; InSize: Integer;
  out OutBuffer: Pointer; out OutSize: Integer);
var
  strm: z_stream;
  BufSize: Integer;
  Ret: Integer;
begin
  OutBuffer := nil;
  OutSize := 0;
  if InSize = 0 then
    Exit;

  FillChar(strm, SizeOf(strm), 0);
  strm.next_in := pBytef(InBuffer);
  strm.avail_in := InSize;

  BufSize := InSize * 3;
  if BufSize < 1024 then
    BufSize := 1024;
  GetMem(OutBuffer, BufSize);
  strm.next_out := pBytef(OutBuffer);
  strm.avail_out := BufSize;

  if inflateInit(strm) <> Z_OK then
  begin
    FreeMem(OutBuffer);
    OutBuffer := nil;
    raise EZDecompressionError.Create('inflateInit failed');
  end;

  try
    repeat
      Ret := inflate(strm, Z_NO_FLUSH);
      if Ret = Z_STREAM_END then
        Break;
      if Ret <> Z_OK then
        raise EZDecompressionError.Create('decompression failed: ' + IntToStr(Ret));

      if strm.avail_out = 0 then
      begin
        BufSize := BufSize * 2;
        ReallocMem(OutBuffer, BufSize);
        strm.next_out := pBytef(PByte(OutBuffer) + strm.total_out);
        strm.avail_out := BufSize - strm.total_out;
      end;
    until False;

    OutSize := strm.total_out;
  finally
    inflateEnd(strm);
  end;
end;

procedure ZCompressStream(InStream, OutStream: TStream; Level: TZCompressionLevel);
var
  CompStream: TZCompressionStream;
begin
  CompStream := TZCompressionStream.Create(OutStream, Level);
  try
    CompStream.CopyFrom(InStream, 0);
  finally
    CompStream.Free;
  end;
end;

procedure ZDecompressStream(InStream, OutStream: TStream);
var
  DecompStream: TZDecompressionStream;
begin
  DecompStream := TZDecompressionStream.Create(InStream);
  try
    OutStream.CopyFrom(DecompStream, 0);
  finally
    DecompStream.Free;
  end;
end;

end.
