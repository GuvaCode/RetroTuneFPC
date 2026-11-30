unit Core.Snapshots;
{$mode delphi}{$H+}
interface
uses Classes, SysUtils;
type
  // Portable field archive from RetroMul; the GUI snapshot queue and storage
  // services are not needed by this single-threaded LCL frontend.
  TStateArchive = class
  private
    FStream: TStream;
    FLoading: Boolean;
  public
    constructor Create(Stream: TStream; Loading: Boolean);
    procedure Field(var Value; Size: Integer);
    property Loading: Boolean read FLoading;
  end;
implementation
constructor TStateArchive.Create(Stream: TStream; Loading: Boolean);
begin inherited Create; FStream:=Stream; FLoading:=Loading; end;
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
end.
