unit Core.Snapshots;
{$mode delphi}{$H+}
interface
uses Classes, SysUtils;
type
  // Portable field archive from RetroMul; the GUI snapshot queue and storage
  // services are not needed by this single-threaded LCL frontend.
  {TStateArchive = class
  private
    FStream: TStream;
    FLoading: Boolean;
  public
    constructor Create(Stream: TStream; Loading: Boolean);
    procedure Field(var Value; Size: Integer);
    property Loading: Boolean read FLoading;
  end;}

  TStateArchive = class
  private
    FStream: TStream;
    FLoading: Boolean;
    FVersion: Cardinal;
  public
    constructor Create(Stream: TStream; Loading: Boolean; Version: Cardinal = 0);
    procedure Field(var Value; Size: Integer);
    // Self-sized append-only records can read their earlier prefix layout.
    procedure CompatibleField(var Value; Size, PreviousSize: Integer; IntermediateSize: Integer = -1);
    // Keep the existing native-width count on save. Accept both widths on load.
    procedure NativeCount(var Value: NativeInt);
    // An optional trailing field, absent in snapshots created before the extension.
    procedure OptionalBytes(var Data: TBytes; MaximumSize: Integer);
    property Loading: Boolean read FLoading;
    // The core payload version; zero for direct, current-layout archives.
    property Version: Cardinal read FVersion;
  end;



implementation

{
constructor TStateArchive.Create(Stream: TStream; Loading: Boolean);
begin
inherited Create;
 FStream:=Stream;
 FLoading:=Loading;

 end;


procedure TStateArchive.Field(var Value; Size: Integer);
var StoredSize: Integer;
begin
  StoredSize:=Size;
  if FLoading then
  begin
    FStream.ReadBuffer(StoredSize,SizeOf(StoredSize));
    if (StoredSize<>Size) or (Size<0) or (Size>FStream.Size-FStream.Position) then
      raise EReadError.Create('Incompatible or truncated snapshot');
    if Size>0 then FStream.ReadBuffer(Value,Size);
  end
  else begin
    FStream.WriteBuffer(StoredSize,SizeOf(StoredSize));
    if Size>0 then FStream.WriteBuffer(Value,Size);
  end;
end;

}

constructor tstatearchive.create(stream: tstream; loading: boolean;
  version: cardinal);
begin
  FStream := Stream;
  FLoading := Loading;
  FVersion := Version;
end;

procedure TStateArchive.Field(var Value; Size: Integer);
var StoredSize: Integer;
begin
  StoredSize := Size;
  if FLoading then
  begin
    FStream.ReadBuffer(StoredSize, SizeOf(StoredSize));
    if (StoredSize <> Size) or (Size < 0) or (Size > FStream.Size - FStream.Position) then
      raise EReadError.CreateFmt('Incompatible or truncated snapshot (field at %d: stored %d, expected %d)', [FStream.Position - SizeOf(StoredSize), StoredSize, Size]);

    if Size > 0 then
      FStream.ReadBuffer(Value, Size);
  end
  else
  begin
    FStream.WriteBuffer(StoredSize, SizeOf(StoredSize));
    if Size > 0 then
      FStream.WriteBuffer(Value, Size);
  end;
end;

procedure TStateArchive.CompatibleField(var Value; Size, PreviousSize: Integer; IntermediateSize: Integer);
var StoredSize: Integer;
begin
  if not FLoading then
  begin
    Field(Value, Size);
    Exit;
  end;
  FStream.ReadBuffer(StoredSize, SizeOf(StoredSize));
  if ((StoredSize <> Size) and (StoredSize <> PreviousSize) and (StoredSize <> IntermediateSize)) or
    (StoredSize < 0) or (IntermediateSize > Size) or
    (PreviousSize < 0) or (PreviousSize > Size) or (StoredSize > FStream.Size - FStream.Position) then
    raise EReadError.Create('Incompatible or truncated extended snapshot field');
  FillChar(Value, Size, 0);
  if StoredSize > 0 then
    FStream.ReadBuffer(Value, StoredSize);
end;

procedure TStateArchive.NativeCount(var Value: NativeInt);
var Stored: Int64;
begin
  if not FLoading then
  begin
    Field(Value, SizeOf(Value));
    Exit;
  end;

  CompatibleField(Stored, SizeOf(Stored), SizeOf(Integer));
  if (Stored < 0) or (Stored > High(Integer)) then
    raise EReadError.Create('Invalid snapshot count');
  Value := NativeInt(Stored);
end;

procedure TStateArchive.OptionalBytes(var Data: TBytes; MaximumSize: Integer);
var
  Count: Integer;
begin
  if FLoading then
  begin
    Data := nil;
    if FStream.Position = FStream.Size then
      Exit;
    Count := 0;
    Field(Count, SizeOf(Count));
    if (Count <= 0) or (Count > MaximumSize) or (Count > FStream.Size - FStream.Position) then
      raise EReadError.Create('Invalid optional snapshot field');
    SetLength(Data, Count);
  end
  else
  begin
    Count := Length(Data);
    if Count = 0 then
      Exit;
    if Count > MaximumSize then
      raise EWriteError.Create('Optional snapshot field is too large');
    Field(Count, SizeOf(Count));
  end;
  Field(Data[0], Count);
end;

end.
