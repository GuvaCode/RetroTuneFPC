unit Core.Storage;
{$mode Delphi}{$H+}

interface

uses
  SysUtils, Classes, IniFiles, Core.Storage.Types
  {$IFDEF IOS}, iOSapi.Foundation{$ENDIF};

const
  ROM_EXTENSION_BIN = '.bin';
  ROM_EXTENSION_M3U = '.m3u';
  ROM_EXTENSION_CUE = '.cue';
  ROM_EXTENSION_ISO = '.iso';
  ROM_EXTENSION_GDI = '.gdi';

type
  TStorageFile = Core.Storage.Types.TStorageFile;
  TStorageSnapshot = Core.Storage.Types.TStorageSnapshot;
  TStorageSelection = Core.Storage.Types.TStorageSelection;
  TStorageSelectionCallback = Core.Storage.Types.TStorageSelectionCallback;
  IStoragePicker = Core.Storage.Types.IStoragePicker;
  IStorage = Core.Storage.Types.IStorage;
  TProc = reference to procedure;
  TStorage = class(TInterfacedObject, IStorage)
  private
    FRoot: string;
    FPicker: IStoragePicker;
    FCheckRomFileSize: Boolean;
    FMaxRomFileSize: Int64;
    function GetRoot: string;
    function GetCheckRomFileSize: Boolean;
    procedure SetCheckRomFileSize(Value: Boolean);
    function GetMaxRomFileSize: Int64;
    procedure SetMaxRomFileSize(Value: Int64);
  public
    constructor Create(const Root: string = ''; const Picker: IStoragePicker = nil);
    class function Default: IStorage; static;
    class function BeginReadCancellation(const CheckCancelled: TProc): IInterface; static;
    class procedure CheckReadCancelled; static;
    function RomFolder(const SystemId: string): string;
    procedure SetRomFolder(const SystemId, Value: string);
    function DetectRomFolder(const Location, SystemId: string): string;
    function OpenRead(const Location: string): TStream; virtual;
    function OpenWrite(const Location: string): TStream;
    function Exists(const Location: string): Boolean;
    function ModifiedTime(const Location: string): TDateTime;
    function FolderExists(const Location: string): Boolean;
    procedure EnsureFolder(const Location: string);
    function Files(const Location: string; Recursive: Boolean = False): TArray<string>;
    function Folders(const Location: string): TArray<string>;
    procedure Delete(const Location: string);
    procedure Replace(const Source, Target: string);
    procedure WriteAtomic(const Location: string; Stream: TStream);
    function ReadBytes(const Location: string): TBytes;
    procedure WriteBytes(const Location: string; const Data: TBytes);
    function ReadText(const Location: string): string;
    function ConfigFile(const SystemId: string): string;
    function ReadConfig(const Location: string): TMemIniFile;
    procedure WriteConfig(Ini: TMemIniFile);
    function SaveRoot: string;
    function SnapshotRoot: string;
    function ScreenshotFile(const RomName: string): string;
    function TemporaryFile(const Extension: string): string;
    function GamePath(const Root, RomName, Identity, Extension: string): string;
    function GameSave(const SystemId, RomName, Identity: string): string;
    function GameSnapshots(const SystemId, RomName, Identity: string): string;
    function Snapshots(const SystemId, RomName, Identity: string): TArray<TStorageSnapshot>;
    function Roms(const SystemId: string): TArray<TStorageFile>;
    function Describe(const Location: string): TStorageFile;
    procedure SelectRom(const Callback: TStorageSelectionCallback);
    property CheckRomFileSize: Boolean read GetCheckRomFileSize write SetCheckRomFileSize;
    property MaxRomFileSize: Int64 read GetMaxRomFileSize write SetMaxRomFileSize;
  end;

{$IFDEF IOS}
function RememberIOSDocumentURL(const URL: NSURL): string;
{$ENDIF}

function ReadRomData(Stream: TStream): TBytes;

implementation

uses
  Core.PlatformServices, System.IOUtils, StrUtils,
  Generics.Collections, Core.Platforms, Core.CD.Disc,
  {$IFDEF ANDROID}
  Core.Storage.Android,
  {$ENDIF}
  {$IFDEF IOS}
  Macapi.Helpers, sha1,
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  Windows,
  {$ELSE}
  BaseUnix, Unix,
  {$ENDIF}
  Types, SyncObjs;

const
  DEFAULT_MAX_ROM_FILE_SIZE = 64 * 1024 * 1024;

type
  TReadCancellationScope = class(TInterfacedObject)
  private
    FPrevious: TReadCancellationScope;
  public
    CheckCancelled: TProc;
    constructor Create(const Check: TProc);
    destructor Destroy; override;
  end;

  TCancellableReadStream = class(TStream)
  private
    FSource: TStream;
    FCheckCancelled: TProc;
  protected
    function GetSize: Int64; override;
  public
    constructor Create(Source: TStream; const Check: TProc);
    destructor Destroy; override;
    function Read(var Buffer; Count: Longint): Longint; override;
    function Write(const Buffer; Count: Longint): Longint; override;
    function Seek(const Offset: Int64; Origin: TSeekOrigin): Int64; override;
  end;

threadvar
  ReadCancellationScope: TReadCancellationScope;

function ReadRomData(Stream: TStream): TBytes;
const
  MAX_ROM_DATA_SIZE = 64 * 1024 * 1024;
var
  Buffer: array[0..65535] of Byte;
  Memory: TMemoryStream;
  Count: Longint;
begin
  if Stream = nil then
    raise EArgumentNilException.Create('Stream');

  Memory := TMemoryStream.Create;
  try
    while True do
    begin
      Count := Stream.Read(Buffer, SizeOf(Buffer));
      if Count = 0 then
        Break;

      if Memory.Size + Count > MAX_ROM_DATA_SIZE then
        raise EReadError.Create('ROM exceeds 64 MiB');

      Memory.WriteBuffer(Buffer, Count);
    end;
    SetLength(Result, Memory.Size);
    if Length(Result) > 0 then
      Move(Memory.Memory^, Result[0], Length(Result));
  finally
    Memory.Free;
  end;
end;

constructor TReadCancellationScope.Create(const Check: TProc);
begin
  inherited Create;
  CheckCancelled := Check;
  FPrevious := ReadCancellationScope;
  ReadCancellationScope := Self;
end;

destructor TReadCancellationScope.Destroy;
begin
  ReadCancellationScope := FPrevious;
  inherited;
end;

constructor TCancellableReadStream.Create(Source: TStream; const Check: TProc);
begin
  inherited Create;
  FSource := Source;
  FCheckCancelled := Check;
end;

destructor TCancellableReadStream.Destroy;
begin
  FSource.Free;
  inherited;
end;

function TCancellableReadStream.GetSize: Int64;
begin
  FCheckCancelled();
  Result := FSource.Size;
end;

function TCancellableReadStream.Read(var Buffer; Count: Longint): Longint;
begin
  FCheckCancelled();
  Result := FSource.Read(Buffer, Count);
end;

function TCancellableReadStream.Write(const Buffer; Count: Longint): Longint;
begin
  raise EWriteError.Create('Read-only stream');
end;

function TCancellableReadStream.Seek(const Offset: Int64; Origin: TSeekOrigin): Int64;
begin
  FCheckCancelled();
  Result := FSource.Seek(Offset, Origin);
end;

class function TStorage.BeginReadCancellation(const CheckCancelled: TProc): IInterface;
begin
  Result := TReadCancellationScope.Create(CheckCancelled);
end;

class procedure TStorage.CheckReadCancelled;
begin
  if (ReadCancellationScope <> nil) and Assigned(ReadCancellationScope.CheckCancelled) then
    ReadCancellationScope.CheckCancelled();
end;

{$IFDEF IOS}
type
  TIOSDocumentGrant = record
    OriginalPath, CurrentPath: string;
    URL: NSURL;
    Scoped: Boolean;
  end;

var
  IOSDocumentGrants: TList<TIOSDocumentGrant>;
  IOSDocumentGrantsLock: TCriticalSection;
  IOSGrantsLoaded: Boolean;

function IOSBookmarkFile: string;
begin
  Result := TPath.Combine(TPath.GetHomePath, 'Library/Application Support/RetroMul/document-access.ini');
end;

procedure LoadIOSDocumentGrants;
var
  Ini: TMemIniFile;
  Sections: TStringList;
  Section, Data, URLStr, PathStr: string;
  Updated, Stale, Scoped: Boolean;
  NSDataObj: TNSData;
  URL: TNSURL;
  Grant: TIOSDocumentGrant;
begin
  if IOSGrantsLoaded then
    Exit;
  IOSGrantsLoaded := True;
  Ini := TMemIniFile.Create(IOSBookmarkFile, TEncoding.UTF8);
  Sections := TStringList.Create;
  try
    Updated := False;
    Ini.ReadSections(Sections);
    for Section in Sections do
    begin
      try
        URLStr := Ini.ReadString(Section, 'Bookmark', '');
        NSDataObj := TNSData.Wrap(TNSData.Alloc.initWithBase64EncodedString(StrToNSStr(URLStr), 0));
        if NSDataObj = nil then
          Continue;
        Stale := False;
        URL := TNSURL.Wrap(TNSURL.OCClass.URLByResolvingBookmarkData(NSDataObj,
            NSURLBookmarkResolutionWithoutUI, nil, @Stale, nil));
        if URL = nil then
          Continue;
        Grant := Default(TIOSDocumentGrant);
        Grant.URL := URL;
        Scoped := URL.startAccessingSecurityScopedResource;
        Grant.Scoped := Scoped;
        Grant.CurrentPath := NSStrToStr(URL.path);
        if (not Scoped) and (not TFile.Exists(Grant.CurrentPath)) and
          (not TDirectory.Exists(Grant.CurrentPath)) then
          Continue;
        Grant.OriginalPath := Ini.ReadString(Section, 'Path', Grant.CurrentPath);
        IOSDocumentGrants.Add(Grant);
        if Stale then
        begin
          NSDataObj := URL.bookmarkDataWithOptions(NSURLBookmarkCreationMinimalBookmark, nil, nil, nil);
          if NSDataObj <> nil then
          begin
            Ini.WriteString(Section, 'Bookmark', NSStrToStr(NSDataObj.base64EncodedStringWithOptions(0)));
            Updated := True;
          end;
        end;
      except
        // A removed document must not prevent opening other games or choosing again.
      end;
    end;
    if Updated then
      Ini.UpdateFile;
  finally
    Sections.Free;
    Ini.Free;
  end;
end;

function RememberIOSDocumentURL(const URL: NSURL): string;
var
  Grant: TIOSDocumentGrant;
  Existing: TIOSDocumentGrant;
  NSDataObj: TNSData;
  Ini: TMemIniFile;
  Section: string;
begin
  if URL = nil then
    raise EArgumentNilException.Create('Document URL');
  Result := NSStrToStr(URL.path);
  if Result = '' then
    raise EInOutError.Create('The document picker returned an empty path');
  IOSDocumentGrantsLock.Enter;
  try
    LoadIOSDocumentGrants;
    for Existing in IOSDocumentGrants do
      if (Result = Existing.CurrentPath) or
        (Copy(Result, 1, Length(IncludeTrailingPathDelimiter(Existing.CurrentPath))) =
         IncludeTrailingPathDelimiter(Existing.CurrentPath)) then
      begin
        Result := Existing.OriginalPath + Copy(Result, Length(Existing.CurrentPath) + 1, MaxInt);
        Exit;
      end;
    Grant := Default(TIOSDocumentGrant);
    Grant.OriginalPath := Result;
    Grant.CurrentPath := Result;
    Grant.URL := URL;
    Grant.Scoped := URL.startAccessingSecurityScopedResource;
    try
      if (not Grant.Scoped) and (not TFile.Exists(Result)) and (not TDirectory.Exists(Result)) then
        raise EInOutError.Create('Cannot access the selected document. Please choose it again.');
      NSDataObj := URL.bookmarkDataWithOptions(NSURLBookmarkCreationMinimalBookmark, nil, nil, nil);
      if NSDataObj = nil then
        raise EInOutError.Create('Cannot preserve access to the selected document');
      ForceDirectories(ExtractFilePath(IOSBookmarkFile));
      Ini := TMemIniFile.Create(IOSBookmarkFile, TEncoding.UTF8);
      try
        Section := SHA1Print(SHA1String(Result));
        Ini.WriteString(Section, 'Path', Result);
        Ini.WriteString(Section, 'Bookmark', NSStrToStr(NSDataObj.base64EncodedStringWithOptions(0)));
        Ini.UpdateFile;
      finally
        Ini.Free;
      end;
      IOSDocumentGrants.Add(Grant);
    except
      if Grant.Scoped then
        URL.stopAccessingSecurityScopedResource;
      raise;
    end;
  finally
    IOSDocumentGrantsLock.Leave;
  end;
end;

function IOSGrantedPath(const Location: string; ToNative: Boolean): string;
var
  Grant: TIOSDocumentGrant;
  Source, Target: string;
  BestLength: Integer;
begin
  Result := Location;
  IOSDocumentGrantsLock.Enter;
  try
    LoadIOSDocumentGrants;
    BestLength := 0;
    for Grant in IOSDocumentGrants do
    begin
      Source := Grant.OriginalPath;
      Target := Grant.CurrentPath;
      if not ToNative then
      begin
        Source := Grant.CurrentPath;
        Target := Grant.OriginalPath;
      end;
      if (Length(Source) > BestLength) and
        ((Location = Source) or
         (Copy(Location, 1, Length(IncludeTrailingPathDelimiter(Source))) =
          IncludeTrailingPathDelimiter(Source))) then
      begin
        BestLength := Length(Source);
        Result := Target + Copy(Location, BestLength + 1, MaxInt);
      end;
    end;
  finally
    IOSDocumentGrantsLock.Leave;
  end;
end;
{$ENDIF}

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

function LogicalStoragePath(const Location: string): string;
begin
  Result := Location;
  {$IFDEF IOS}
  Result := IOSGrantedPath(Location, False);
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  if (Length(Result) >= 8) and SameText(Copy(Result, 1, 8), '\\?\UNC\') then
    Result := '\\' + Copy(Result, 9, MaxInt)
  else if Pos('\\?\', Result) = 1 then
    Result := Copy(Result, 5, MaxInt);
  {$ENDIF}
end;

function SafeName(const Value: string): string;
begin
  Result := Trim(Value);
  if (Result = '') or (Result = '.') or (Result = '..') or
    (Pos('/', Result) > 0) or (Pos('\', Result) > 0) or (Pos(':', Result) > 0) then
    raise EArgumentException.Create('Invalid storage name: ' + Value);
end;

{ TStorage }

constructor TStorage.Create(const Root: string; const Picker: IStoragePicker);
var
  Ini: TMemIniFile;
  LegacyRoot: string;
  platform: TPlatformInfo;
begin
  inherited Create;
  FCheckRomFileSize := True;
  FMaxRomFileSize := DEFAULT_MAX_ROM_FILE_SIZE;
  FRoot := Root;
  if FRoot = '' then
  begin
    FRoot := TPath.GetDocumentsPath;
    if (FRoot = '') or (not TPath.IsPathRooted(FRoot)) then
      FRoot := TPath.GetHomePath;
    if (FRoot = '') or (not TPath.IsPathRooted(FRoot)) then
      raise EInOutError.Create('Cannot determine storage directory');
    FRoot := TPath.Combine(FRoot, 'RetroMul');
  end;
  FRoot := ExpandFileName(FRoot);
  FPicker := Picker;
  Ini := ReadConfig(ConfigFile('config'));
  try
    LegacyRoot := Ini.ReadString('General', 'Path', '');
    if LegacyRoot <> '' then
    begin
      for platform in TPlatformRegistry.All do
        if not Ini.ValueExists('RomFolders', platform.Id) then
          Ini.WriteString('RomFolders', platform.Id, DetectRomFolder(LegacyRoot, platform.Id));
      Ini.DeleteKey('General', 'Path');
      WriteConfig(Ini);
    end;
  finally
    Ini.Free;
  end;
end;

class function TStorage.Default: IStorage;
begin
  Result := TStorage.Create;
end;

function TStorage.GetRoot: string;
begin
  Result := FRoot;
end;

function TStorage.RomFolder(const SystemId: string): string;
var
  platform: TPlatformInfo;
  Ini: TMemIniFile;
begin
  platform := TPlatformRegistry.Require(SystemId);
  Ini := ReadConfig(ConfigFile('config'));
  try
    Result := Trim(Ini.ReadString('RomFolders', platform.Id, ''));
  finally
    Ini.Free;
  end;
end;

function TStorage.DetectRomFolder(const Location, SystemId: string): string;
var
  platform: TPlatformInfo;
  Children: TArray<string>;
  Alias, Child, Name: string;
  OwnerPlatform: TPlatformInfo;
begin
  Result := '';
  platform := TPlatformRegistry.Require(SystemId);
  Children := Folders(Location);
  for Alias in platform.ScanFolders do
  begin
    if TPlatformRegistry.Find(Alias, OwnerPlatform) and (OwnerPlatform.Id <> platform.Id) then
      Continue;
    for Child in Children do
    begin
      Name := ExtractFileName(ExcludeTrailingPathDelimiter(Child));
      {$IFDEF ANDROID}
      if Pos('content://', LowerCase(Child)) = 1 then
        Name := TAndroidStorage.Describe(Child).Name;
      {$ENDIF}
      if SameText(Name, Alias) then
        Exit(Child);
    end;
  end;
end;

function TStorage.GetCheckRomFileSize: Boolean;
begin
  Result := FCheckRomFileSize;
end;

procedure TStorage.SetCheckRomFileSize(Value: Boolean);
begin
  FCheckRomFileSize := Value;
end;

function TStorage.GetMaxRomFileSize: Int64;
begin
  Result := FMaxRomFileSize;
end;

procedure TStorage.SetMaxRomFileSize(Value: Int64);
begin
  if Value <= 0 then
    raise EArgumentOutOfRangeException.Create('MaxRomFileSize must be positive (bytes)');
  FMaxRomFileSize := Value;
end;

procedure TStorage.SetRomFolder(const SystemId, Value: string);
var
  Ini: TMemIniFile;
begin
  Ini := ReadConfig(ConfigFile('config'));
  try
    Ini.WriteString('RomFolders', TPlatformRegistry.Require(SystemId).Id, Trim(Value));
    Ini.DeleteKey('General', 'Path');
    WriteConfig(Ini);
  finally
    Ini.Free;
  end;
end;

function TStorage.OpenRead(const Location: string): TStream;
begin
  CheckReadCancelled;
  {$IFDEF ANDROID}
  if Pos('content://', Location) = 1 then
    Result := TAndroidStorage.OpenUri(Location)
  else
  {$ENDIF}
    Result := TFileStream.Create(NativeStoragePath(Location), fmOpenRead or fmShareDenyWrite);
  if (ReadCancellationScope <> nil) and Assigned(ReadCancellationScope.CheckCancelled) then
    Result := TCancellableReadStream.Create(Result, ReadCancellationScope.CheckCancelled);
end;

function TStorage.OpenWrite(const Location: string): TStream;
begin
  {$IFDEF ANDROID}
  if Pos('content://', Location) = 1 then
    Exit(TAndroidStorage.OpenWriteUri(Location));
  {$ENDIF}
  EnsureFolder(ExtractFilePath(ExpandFileName(Location)));
  Result := TFileStream.Create(NativeStoragePath(Location), fmCreate);
end;

function TStorage.Exists(const Location: string): Boolean;
begin
  {$IFDEF ANDROID}
  if Pos('content://', Location) = 1 then
    Exit(TAndroidStorage.Exists(Location));
  {$ENDIF}
  Result := TFile.Exists(NativeStoragePath(Location));
end;

function TStorage.ModifiedTime(const Location: string): TDateTime;
begin
  {$IFDEF ANDROID}
  if Pos('content://', Location) = 1 then
    Exit(TAndroidStorage.ModifiedTime(Location));
  {$ENDIF}
  Result := TFile.GetLastWriteTime(NativeStoragePath(Location));
end;

function TStorage.FolderExists(const Location: string): Boolean;
begin
  {$IFDEF ANDROID}
  if Pos('content://', Location) = 1 then
    Exit(TAndroidStorage.Exists(Location));
  {$ENDIF}
  Result := TDirectory.Exists(NativeStoragePath(Location));
end;

procedure TStorage.EnsureFolder(const Location: string);
begin
  TDirectory.CreateDirectory(NativeStoragePath(Location));
end;

function TStorage.Files(const Location: string; Recursive: Boolean): TArray<string>;
var
  Items: TArray<TStorageFile>;
  Option: TSearchOption;
  i: Integer;
begin
  {$IFDEF ANDROID}
  if Pos('content://', Location) = 1 then
  begin
    Items := TAndroidStorage.Enumerate(Location, Recursive);
    SetLength(Result, Length(Items));
    for i := 0 to High(Items) do
      Result[i] := Items[i].Location;
    Exit;
  end;
  {$ENDIF}
  if not FolderExists(Location) then
    Exit(nil);
  if Recursive then
    Option := TSearchOption.soAllDirectories
  else
    Option := TSearchOption.soTopDirectoryOnly;
  Result := TDirectory.GetFiles(NativeStoragePath(Location), '*', Option);
  for i := 0 to High(Result) do
    Result[i] := LogicalStoragePath(Result[i]);
end;

function TStorage.Folders(const Location: string): TArray<string>;
var
  Items: TArray<TStorageFile>;
  i: Integer;
begin
  {$IFDEF ANDROID}
  if Pos('content://', Location) = 1 then
  begin
    Items := TAndroidStorage.Enumerate(Location, False, True);
    SetLength(Result, Length(Items));
    for i := 0 to High(Items) do
      Result[i] := Items[i].Location;
    Exit;
  end;
  {$ENDIF}
  if not FolderExists(Location) then
    Exit(nil);
  Result := TDirectory.GetDirectories(NativeStoragePath(Location));
  for i := 0 to High(Result) do
    Result[i] := LogicalStoragePath(Result[i]);
end;

procedure TStorage.Delete(const Location: string);
begin
  if Exists(Location) then
    TFile.Delete(NativeStoragePath(Location));
end;

procedure TStorage.Replace(const Source, Target: string);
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

procedure TStorage.WriteAtomic(const Location: string; Stream: TStream);
var
  Temporary: string;
  Output: TStream;
  FStream: TFileStream;
begin
  if Pos('content://', Location) = 1 then
    raise ENotSupportedException.Create('Document providers do not guarantee atomic replacement; use OpenWrite for document export');

  Temporary := TPath.Combine(ExtractFilePath(Location),
    StringReplace(StringReplace(StringReplace(TGUID.NewGuid.ToString, '{', '', [rfReplaceAll]),
      '}', '', [rfReplaceAll]), '-', '', [rfReplaceAll]) + '.tmp');
  try
    Output := OpenWrite(Temporary);
    try
      Stream.Position := 0;
      Output.CopyFrom(Stream, Stream.Size);
      FStream := TFileStream(Output);
      {$IFDEF MSWINDOWS}
      if not FlushFileBuffers(FStream.Handle) then
        RaiseLastOSError;
      {$ELSE}
      if fpFsync(FStream.Handle) <> 0 then
        RaiseLastOSError;
      {$ENDIF}
    finally
      Output.Free;
    end;
    Replace(Temporary, Location);
  finally
    Delete(Temporary);
  end;
end;

function TStorage.ReadBytes(const Location: string): TBytes;
var
  Input: TStream;
begin
  Input := OpenRead(Location);
  try
    Result := ReadRomData(Input);
  finally
    Input.Free;
  end;
end;

procedure TStorage.WriteBytes(const Location: string; const Data: TBytes);
var
  Stream: TBytesStream;
begin
  Stream := TBytesStream.Create(Data);
  try
    WriteAtomic(Location, Stream);
  finally
    Stream.Free;
  end;
end;

function TStorage.ReadText(const Location: string): string;
var
  Data: TBytes;
  Encoding: TEncoding;
  Offset: Integer;
begin
  Data := ReadBytes(Location);
  Encoding := nil;
  Offset := TEncoding.GetBufferEncoding(Data, Encoding, TEncoding.UTF8);
  Result := Encoding.GetString(Data, Offset, Length(Data) - Offset);
end;

function TStorage.ConfigFile(const SystemId: string): string;
var
  SettingsId: string;
  platform: TPlatformInfo;
begin
  SettingsId := SystemId;
  if TPlatformRegistry.Find(SystemId, platform) then
    SettingsId := platform.SettingsCoreId;
  Result := TPath.Combine(FRoot, SafeName(SettingsId) + '.ini');
end;

function TStorage.ReadConfig(const Location: string): TMemIniFile;
var
  Lines: TStringList;
begin
  Result := TMemIniFile.Create('', TEncoding.UTF8);
  try
    Result.Rename(Location, False);
    if Exists(Location) then
    begin
      Lines := TStringList.Create;
      try
        Lines.Text := ReadText(Location);
        Result.SetStrings(Lines);
      finally
        Lines.Free;
      end;
    end;
  except
    Result.Free;
    raise;
  end;
end;

procedure TStorage.WriteConfig(Ini: TMemIniFile);
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Ini.GetStrings(Lines);
    WriteBytes(Ini.FileName, TEncoding.UTF8.GetBytes(Lines.Text));
  finally
    Lines.Free;
  end;
end;

function TStorage.SaveRoot: string;
begin
  Result := TPath.Combine(FRoot, 'saves');
end;

function TStorage.SnapshotRoot: string;
begin
  Result := TPath.Combine(FRoot, 'snapshots');
end;

function TStorage.ScreenshotFile(const RomName: string): string;
var
  Name: string;
  i: Integer;
begin
  Name := ChangeFileExt(ExtractFileName(RomName), '');
  for i := 1 to Length(Name) do
    if (Ord(Name[i]) < 32) or CharInSet(Name[i], ['<', '>', ':', '"', '/', '\', '|', '?', '*']) then
      Name[i] := '_';
  if Name = '' then
    Name := 'Game';
  Result := TPath.Combine(TPath.Combine(FRoot, 'screenshots'),
    Copy(Name, 1, 80) + '_' + FormatDateTime('yyyymmdd_hhnnss_zzz', Now) + '_' +
    TGUID.NewGuid.ToString + '.png');
end;

function TStorage.TemporaryFile(const Extension: string): string;
begin
  if (Pos('/', Extension) > 0) or (Pos('\', Extension) > 0) then
    raise EArgumentException.Create('Invalid temporary file extension');
  Result := TPath.Combine(TPath.Combine(FRoot, 'cache'), TGUID.NewGuid.ToString + Extension);
end;

function TStorage.GamePath(const Root, RomName, Identity, Extension: string): string;
var
  Candidates: TArray<string>;
  Path, Name, Title: string;
  i: Integer;
begin
  Result := '';
  Candidates := Files(Root);
  if Extension = '' then
    Candidates := Folders(Root);
  for Path in Candidates do
  begin
    Name := ExtractFileName(Path);
    if SameText(Name, Identity + Extension) or EndsText('_' + Identity + Extension, Name) then
    begin
      if Result <> '' then
        raise EInOutError.Create('Multiple saves for game ' + Identity);
      Result := Path;
    end;
  end;
  if Result <> '' then
    Exit;
  Title := Trim(ChangeFileExt(ExtractFileName(RomName), ''));
  for i := 1 to Length(Title) do
    if (Ord(Title[i]) < 32) or CharInSet(Title[i], ['<', '>', ':', '"', '/', '\', '|', '?', '*']) then
      Title[i] := '_';
  Title := Trim(Copy(Title, 1, 80));
  if Title = '' then
    Title := 'Game';
  Result := TPath.Combine(Root, Title + '_' + SafeName(Identity) + Extension);
end;

function GameIdentity(const SystemId, Identity: string): string;
begin
  Result := Identity;
  if (not PlatformServices(SystemId).UnprefixedSaveIdentity) and
     (not StartsText(UpperCase(SystemId) + '-', Identity)) then
    Result := UpperCase(SafeName(SystemId)) + '-' + Identity;
end;

function TStorage.GameSave(const SystemId, RomName, Identity: string): string;
begin
  Result := GamePath(SaveRoot, RomName, GameIdentity(SystemId, Identity), '.sav');
end;

function TStorage.GameSnapshots(const SystemId, RomName, Identity: string): string;
begin
  Result := GamePath(SnapshotRoot, RomName, GameIdentity(SystemId, Identity), '');
end;

function TStorage.Snapshots(const SystemId, RomName, Identity: string): TArray<TStorageSnapshot>;
var
  List: TList<TStorageSnapshot>;
  Path: string;
  Item: TStorageSnapshot;
begin
  List := TList<TStorageSnapshot>.Create;
  try
    for Path in Files(GameSnapshots(SystemId, RomName, Identity)) do
      if SameText(ExtractFileExt(Path), '.snapshot') then
      begin
        Item := Default(TStorageSnapshot);
        Item.Name := ChangeFileExt(ExtractFileName(Path), '');
        Item.Location := Path;
        Item.PreviewLocation := ChangeFileExt(Path, '.png');
        if not Exists(Item.PreviewLocation) then
          Item.PreviewLocation := ChangeFileExt(Path, '.bmp');
        if not Exists(Item.PreviewLocation) then
          Item.PreviewLocation := '';
        Item.Modified := ModifiedTime(Path);
        List.Add(Item);
      end;
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TStorage.Describe(const Location: string): TStorageFile;
begin
  {$IFDEF ANDROID}
  if Pos('content://', Location) = 1 then
    Exit(TAndroidStorage.Describe(Location));
  {$ENDIF}
  Result := Default(TStorageFile);
  Result.Location := Location;
  Result.Name := ExtractFileName(Location);
  Result.Size := TFile.GetSize(NativeStoragePath(Location));
end;

function TStorage.Roms(const SystemId: string): TArray<TStorageFile>;
var
  Folder: string;
  Items: TList<TStorageFile>;
  Extensions, CueNames, PlaylistDiscs, TrackFiles: TStringList;
  platform: TPlatformInfo;
  Extension: string;
  Candidates: TArray<TStorageFile>;
  Locations: TArray<string>;
  i, j: Integer;
  Features: TLibraryFeatures;
  DiscSystem: Boolean;
  Candidate: TStorageFile;
  Item: TStorageFile;
  Stream: TStream;
  Discs: TArray<string>;
  Disc: string;
  Tracks: TArray<string>;
  Track: string;
  Directory, BaseName: string;
  TrackStart, TrackNumber: Integer;
begin
  Folder := RomFolder(SystemId);
  if Folder = '' then
    Exit(nil);
  Items := TList<TStorageFile>.Create;
  Extensions := TStringList.Create;
  CueNames := TStringList.Create;
  PlaylistDiscs := TStringList.Create;
  TrackFiles := TStringList.Create;
  try
    TrackFiles.CaseSensitive := False;
    TrackFiles.Sorted := True;
    TrackFiles.Duplicates := dupIgnore;
    PlaylistDiscs.Sorted := True;
    PlaylistDiscs.Duplicates := dupIgnore;
    {$IFDEF MSWINDOWS}
    PlaylistDiscs.CaseSensitive := False;
    {$ELSE}
    PlaylistDiscs.CaseSensitive := True;
    {$ENDIF}
    CueNames.CaseSensitive := False;
    CueNames.Sorted := True;
    CueNames.Duplicates := dupIgnore;
    Extensions.CaseSensitive := False;
    Extensions.Sorted := True;
    Extensions.Duplicates := dupIgnore;
    for platform in TPlatformRegistry.All do
      for Extension in platform.Extensions do
        Extensions.Add(Extension);
    {$IFDEF ANDROID}
    if Pos('content://', LowerCase(Folder)) = 1 then
      Candidates := TAndroidStorage.Enumerate(Folder, True)
    else
    {$ENDIF}
    begin
      Locations := Files(Folder, True);
      SetLength(Candidates, Length(Locations));
      for i := 0 to High(Locations) do
      begin
        Candidates[i] := Describe(Locations[i]);
        Candidates[i].RelativePath := StringReplace(
          ExtractRelativePath(IncludeTrailingPathDelimiter(ExpandFileName(Folder)),
            ExpandFileName(Locations[i])), '\', '/', [rfReplaceAll]);
      end;
    end;
    Features := PlatformServices(SystemId).LibraryFeatures;
    DiscSystem := TLibraryFeature.CueTracks in Features;
    if TLibraryFeature.Playlists in Features then
      for i := 0 to High(Candidates) do
        if SameText(ExtractFileExt(Candidates[i].Name), ROM_EXTENSION_M3U) then
        try
          Stream := OpenRead(Candidates[i].Location);
          try
            Discs := ReadCDPlaylist(Stream, Self, Candidates[i].Location, SystemId);
            for Disc in Discs do
              PlaylistDiscs.Add(Disc);
          finally
            Stream.Free;
          end;
        except
          on E: EAbort do
            raise;
          on E: Exception do
            Continue;
        end;
    for i := 0 to High(Candidates) do
      if SameText(ExtractFileExt(Candidates[i].Name), ROM_EXTENSION_CUE) then
        CueNames.Add(ChangeFileExt(Candidates[i].RelativePath, ''));
    if TLibraryFeature.GdiTracks in Features then
      for i := 0 to High(Candidates) do
        if SameText(ExtractFileExt(Candidates[i].Name), ROM_EXTENSION_GDI) then
        try
          Directory := Copy(Candidates[i].RelativePath, 1,
            Length(Candidates[i].RelativePath) - Length(Candidates[i].Name));
          Stream := OpenRead(Candidates[i].Location);
          try
            Tracks := ReadGDITrackNames(Stream);
            for Track in Tracks do
              TrackFiles.Add(Directory + Track);
          finally
            Stream.Free;
          end;
        except
          on E: EAbort do
            raise;
          on E: Exception do
            Continue;
        end;
    for i := 0 to High(Candidates) do
    begin
      Item := Candidates[i];
      if PlaylistDiscs.IndexOf(Item.Location) >= 0 then
        Continue;
      if Extensions.IndexOf(ExtractFileExt(Item.Name)) < 0 then
        Continue;
      if TrackFiles.IndexOf(Item.RelativePath) >= 0 then
        Continue;
      if DiscSystem and
        (SameText(ExtractFileExt(Item.Name), ROM_EXTENSION_BIN) or
         SameText(ExtractFileExt(Item.Name), ROM_EXTENSION_ISO)) then
      begin
        BaseName := ChangeFileExt(Item.Name, '');
        Directory := Copy(Item.RelativePath, 1, Length(Item.RelativePath) - Length(Item.Name));
        if CueNames.IndexOf(Directory + BaseName) >= 0 then
          Continue;
        if SameText(ExtractFileExt(Item.Name), ROM_EXTENSION_BIN) and
           (Length(BaseName) > 0) and (BaseName[Length(BaseName)] = ')') then
        begin
          TrackStart := LastDelimiter(' (track ', LowerCase(BaseName));
          if TrackStart > 0 then
          begin
            if TryStrToInt(Copy(BaseName, TrackStart + 8,
              Length(BaseName) - TrackStart - 9), TrackNumber) and
              (TrackNumber > 0) and
              (CueNames.IndexOf(Directory + Copy(BaseName, 1, TrackStart - 1)) >= 0) then
              Continue;
          end;
        end;
      end;
      Items.Add(Item);
    end;
    Result := Items.ToArray;
  finally
    TrackFiles.Free;
    PlaylistDiscs.Free;
    CueNames.Free;
    Extensions.Free;
    Items.Free;
  end;
end;

procedure TStorage.SelectRom(const Callback: TStorageSelectionCallback);
begin
  if FPicker = nil then
    raise ENotSupportedException.Create('No storage picker is configured');
  FPicker.Select(False, Callback);
end;

{$IFDEF IOS}
initialization
  IOSDocumentGrants := TList<TIOSDocumentGrant>.Create;
  IOSDocumentGrantsLock := TCriticalSection.Create;

finalization
  if IOSDocumentGrants <> nil then
  begin
    for Grant in IOSDocumentGrants do
      if Grant.Scoped then
        Grant.URL.stopAccessingSecurityScopedResource;
    IOSDocumentGrants.Free;
  end;
  IOSDocumentGrantsLock.Free;
{$ENDIF}

end.
