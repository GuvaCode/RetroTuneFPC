unit NES.State;
{$mode Delphi}{$H+}
interface

uses
  Classes;

type
  // Explicit field serialization: never persist object pointers or callbacks.
  // Bump the file version whenever the serialized field order/layout changes.
  TNesStateArchive = class
  private
    FStream: TStream;
    FLoading: Boolean;
    FVersion: Integer;
  public
    constructor Create(Stream: TStream; Loading: Boolean; Version: Integer = 3);
    property Version: Integer read FVersion;
    property Loading: Boolean read FLoading;
    procedure Field(var Value; Size: Integer);
  end;

procedure ReplaceSnapshotFile(const Temporary, Destination: string);

implementation

uses
  {$IFDEF MSWINDOWS}
  Windows,
  {$ELSE}
  //Posix.Stdio,
  BaseUnix,
  {$ENDIF}
 // Core.Storage,
  SysUtils;

constructor TNesStateArchive.Create(Stream: TStream; Loading: Boolean; Version: Integer);
begin
  inherited Create;
  FStream := Stream;
  FLoading := Loading;
  FVersion := Version;
end;

procedure TNesStateArchive.Field(var Value; Size: Integer);
var StoredSize: Integer;
begin
  StoredSize := Size;
  if FLoading then
  begin
    FStream.ReadBuffer(StoredSize, SizeOf(StoredSize));
    if (StoredSize <> Size) or (Size > FStream.Size - FStream.Position) then
      raise EReadError.Create('Incompatible or truncated snapshot');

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

function NativeStoragePath(const Location: string): string;
var
  S: string;
begin
  {$IFDEF MSWINDOWS}
  S := StringReplace(Location, '/', '\', [rfReplaceAll]);
  if Pos('\\?\', S) = 1 then
    Exit(S);
  S := ExpandFileName(S);
  if Pos('\\', S) = 1 then
    Result := '\\?\UNC\' + Copy(S, 3, MaxInt)
  else
    Result := '\\?\' + S;
  {$ELSE}
    {$IFDEF IOS}
    Result := IOSGrantedPath(Location, True);
    {$ELSE}
    Result := Location;
    {$ENDIF}
  {$ENDIF}
end;


   procedure Replace(const Source, Target: string);
{$IFNDEF MSWINDOWS}
var
  Src, Dst: UTF8String;
{$ENDIF}
begin
  {$IFDEF MSWINDOWS}
  if not MoveFileEx(PChar(NativeStoragePath(Source)), PChar(NativeStoragePath(Target)),
    MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
    RaiseLastOSError;
  {$ELSE}
  Src := UTF8String(NativeStoragePath(Source));
  Dst := UTF8String(NativeStoragePath(Target));
  if fpRename(PAnsiChar(Src), PAnsiChar(Dst)) <> 0 then
    RaiseLastOSError;
  {$ENDIF}
end;

procedure ReplaceSnapshotFile(const Temporary, Destination: string);
begin







  //TStorage.Default.
  Replace(Temporary, Destination);
end;

end.

