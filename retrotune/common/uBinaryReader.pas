unit uBinaryReader;

{$mode delphi}
{$H+}
{$R+}
{$Q+}

interface

uses Classes, SysUtils;

type
  EModuleFormatError = class(Exception);

  TByteArray = array of Byte;

  TBinaryReader = class
  private
    FData: TByteArray;
    FStart: NativeUInt;
    FSize: NativeUInt;
    FPosition: NativeUInt;
    function GetRemaining: NativeUInt;
    procedure Need(const Count: NativeUInt);
  public
    constructor Create(const Data: TByteArray); overload;
    constructor CreateSlice(const Data: TByteArray; const Offset, Count: NativeUInt); overload;
    class function FromFile(const FileName: string): TBinaryReader; static;
    function CanRead(const Count: NativeUInt): Boolean;
    procedure Seek(const NewPosition: NativeUInt);
    procedure Skip(const Count: NativeUInt);
    function ReadU8: Byte;
    function ReadS8: ShortInt;
    function ReadU16LE: Word;
    function ReadU16BE: Word;
    function ReadS16LE: SmallInt;
    function ReadU24LE: Cardinal;
    function ReadU32LE: Cardinal;
    function ReadU32BE: Cardinal;
    function ReadS32LE: LongInt;
    function ReadBytes(const Count: NativeUInt): TByteArray;
    // like ReadBytes, but tolerates a truncated file - returns as many bytes as there are
    function ReadBytesUpTo(const Count: NativeUInt): TByteArray;
    function ReadFixedString(const Count: NativeUInt): RawByteString;
    function ReadChunk(const Count: NativeUInt): TBinaryReader;
    function PeekU8(const RelativeOffset: NativeUInt = 0): Byte;
    function MatchAscii(const Value: RawByteString; const RelativeOffset: NativeUInt = 0): Boolean;
    property Position: NativeUInt read FPosition;
    property Size: NativeUInt read FSize;
    property Remaining: NativeUInt read GetRemaining;
    property Data: TByteArray read FData;
  end;

implementation

constructor TBinaryReader.Create(const Data: TByteArray);
begin
  inherited Create;
  FData := Data;
  FStart := 0;
  FSize := Length(Data);
  FPosition := 0;
end;

constructor TBinaryReader.CreateSlice(const Data: TByteArray; const Offset, Count: NativeUInt);
begin
  inherited Create;
  if (Offset > NativeUInt(Length(Data))) or (Count > NativeUInt(Length(Data)) - Offset) then
    raise EModuleFormatError.Create('Invalid binary data slice');
  FData := Data;
  FStart := Offset;
  FSize := Count;
  FPosition := 0;
end;

class function TBinaryReader.FromFile(const FileName: string): TBinaryReader;
var
  Stream: TFileStream;
  Bytes: TByteArray;
  N: Int64;

begin
  Stream := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    N := Stream.Size;
    if (N < 0) or (UInt64(N) > High(NativeUInt)) then
      raise EModuleFormatError.Create('File is too large');
    SetLength(Bytes, NativeUInt(N));
    if N <> 0 then
      Stream.ReadBuffer(Bytes[0], N);
  finally
    Stream.Free;
  end;
  Result := TBinaryReader.Create(Bytes);
end;

function TBinaryReader.GetRemaining: NativeUInt;
begin
  Result := FSize - FPosition;
end;

procedure TBinaryReader.Need(const Count: NativeUInt);
begin
  if not CanRead(Count) then
    raise EModuleFormatError.CreateFmt('Unexpected end of file at offset %d', [FStart + FPosition]);
end;

function TBinaryReader.CanRead(const Count: NativeUInt): Boolean;
begin
  Result := Count <= FSize - FPosition;
end;

procedure TBinaryReader.Seek(const NewPosition: NativeUInt);
begin
  if NewPosition > FSize then
    raise EModuleFormatError.CreateFmt('Seek beyond end of file: %d', [NewPosition]);
  FPosition := NewPosition;
end;

procedure TBinaryReader.Skip(const Count: NativeUInt);
begin
  Need(Count);
  Inc(FPosition, Count);
end;

function TBinaryReader.ReadU8: Byte;
begin
  Need(1);
  Result := FData[FStart + FPosition];
  Inc(FPosition);
end;

function TBinaryReader.ReadS8: ShortInt;
begin
  Result := ShortInt(ReadU8);
end;

function TBinaryReader.ReadU16LE: Word;
var
  B0, B1: Byte;
begin
  B0 := ReadU8;
  B1 := ReadU8;
  Result := Word(B0) or (Word(B1) shl 8);
end;

function TBinaryReader.ReadU16BE: Word;
var
  B0, B1: Byte;
begin
  B0 := ReadU8;
  B1 := ReadU8;
  Result := (Word(B0) shl 8) or Word(B1);
end;

function TBinaryReader.ReadS16LE: SmallInt;
begin
  Result := SmallInt(ReadU16LE);
end;

function TBinaryReader.ReadU24LE: Cardinal;
begin
  Result := Cardinal(ReadU8) or (Cardinal(ReadU8) shl 8) or (Cardinal(ReadU8) shl 16);
end;

function TBinaryReader.ReadU32LE: Cardinal;
begin
  Result := Cardinal(ReadU8) or (Cardinal(ReadU8) shl 8) or (Cardinal(ReadU8) shl 16) or (Cardinal(ReadU8) shl 24);
end;

function TBinaryReader.ReadU32BE: Cardinal;
begin
  Result := (Cardinal(ReadU8) shl 24) or (Cardinal(ReadU8) shl 16) or (Cardinal(ReadU8) shl 8) or Cardinal(ReadU8);
end;

function TBinaryReader.ReadS32LE: LongInt;
begin
  Result := LongInt(ReadU32LE);
end;

function TBinaryReader.ReadBytes(const Count: NativeUInt): TByteArray;
begin
  Result := nil;
  Need(Count);
  SetLength(Result, Count);
  if Count <> 0 then
    Move(FData[FStart + FPosition], Result[0], Count);
  Inc(FPosition, Count);
end;

function TBinaryReader.ReadBytesUpTo(const Count: NativeUInt): TByteArray;
var
  N: NativeUInt;
begin
  N := Count;
  if N > Remaining then
    N := Remaining;
  Result := ReadBytes(N);
end;

function TBinaryReader.ReadFixedString(const Count: NativeUInt): RawByteString;
var
  Bytes: TByteArray;
  I, Actual: NativeUInt;
begin
  Bytes := ReadBytes(Count);
  Actual := Count;
  if Count <> 0 then
    for I := 0 to Count - 1 do
      if Bytes[I] = 0 then begin
        Actual := I;
        Break
      end;
  SetLength(Result, Actual);
  if Actual <> 0 then
    Move(Bytes[0], Result[1], Actual);
end;

function TBinaryReader.ReadChunk(const Count: NativeUInt): TBinaryReader;
begin
  Need(Count);
  Result := TBinaryReader.CreateSlice(FData, FStart + FPosition, Count);
  Inc(FPosition, Count);
end;

function TBinaryReader.PeekU8(const RelativeOffset: NativeUInt): Byte;
begin
  if RelativeOffset >= Remaining then
    raise EModuleFormatError.Create('Peek beyond end of file');
  Result := FData[FStart + FPosition + RelativeOffset];
end;

function TBinaryReader.MatchAscii(const Value: RawByteString; const RelativeOffset: NativeUInt): Boolean;
var
  I, N: NativeUInt;
begin
  N := Length(Value);
  if (RelativeOffset > Remaining) or (N > Remaining - RelativeOffset) then
    Exit(False);
  if N <> 0 then
    for I := 0 to N - 1 do
      if FData[FStart + FPosition + RelativeOffset + I] <> Byte(Value[I + 1]) then
        Exit(False);
  Result := True;
end;

end.
