unit ZXTunePlaylists;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, ZXTuneList, PlayListIntf;

type
  TPlaylistFormat = (pfUnknown, pfXSPF, pfZXSpectrumSCE);

  TPlaylistLoadResult = record
    Success: Boolean;
    Format: TPlaylistFormat;
    TracksLoaded: Integer;
    BasePath: string;
    ErrorMsg: string;
  end;

  TPlaylistProgress = procedure(Sender: TObject; Current, Total: Integer;
    const FileName: string) of object;

  { Менеджер плейлистов. Все методы — классовые (статичные). }
  TPlaylistManager = class
  public
    class function DetectFormat(const FileName: string): TPlaylistFormat;

    class function LoadTo(const FileName: string; List: TZXTuneList;
      ResolvePaths: Boolean = True;
      Progress: TPlaylistProgress = nil): TPlaylistLoadResult;

    class function LoadXSPF(const FileName: string; List: TZXTuneList;
      ResolvePaths: Boolean; Progress: TPlaylistProgress): TPlaylistLoadResult;

    class function LoadZXSpectrumSCE(const FileName: string; List: TZXTuneList;
      ResolvePaths: Boolean; Progress: TPlaylistProgress): TPlaylistLoadResult;

    class function SaveToXSPF(const FileName: string; List: TZXTuneList;
      const PlaylistName: string = 'playlist';
      RelativePaths: Boolean = True): Boolean;

    { Утилиты }
    class function URLDecode(const S: string): string;
    class function URLEncode(const S: string): string;
    class function ResolvePath(const BasePath, RelPath: string): string;
  end;

implementation

uses
  Laz2_DOM, Laz2_XMLRead, Laz2_XMLWrite, LazFileUtils, FileUtil;

{ ===================== Утилиты ===================== }

class function TPlaylistManager.URLDecode(const S: string): string;
var
  i, Len: Integer;
  c: Char;
  Hex: string;
begin
  Result := '';
  i := 1;
  Len := Length(S);
  while i <= Len do
  begin
    c := S[i];
    if (c = '%') and (i + 2 <= Len) then
    begin
      Hex := Copy(S, i + 1, 2);
      try
        Result := Result + Chr(StrToInt('$' + Hex));
        Inc(i, 3);
      except
        Result := Result + c;
        Inc(i);
      end;
    end
    else if c = '+' then
    begin
      Result := Result + ' ';
      Inc(i);
    end
    else
    begin
      Result := Result + c;
      Inc(i);
    end;
  end;
end;

class function TPlaylistManager.URLEncode(const S: string): string;
var
  i: Integer;
  c: Char;
  Utf8: UTF8String;
begin
  Result := '';
  Utf8 := UTF8String(S);
  i := 1;
  while i <= Length(Utf8) do
  begin
    c := Char(Utf8[i]);
    if (c in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~', '/']) then
      Result := Result + c
    else
      Result := Result + '%' + IntToHex(Byte(Utf8[i]), 2);
    Inc(i);
  end;
end;

class function TPlaylistManager.ResolvePath(const BasePath, RelPath: string): string;
var
  P: string;
begin
  P := StringReplace(RelPath, '\', PathDelim, [rfReplaceAll]);
  P := StringReplace(P, '/', PathDelim, [rfReplaceAll]);
  if P = '' then
    Exit('');
  if FilenameIsAbsolute(P) then
    Result := ExpandFileName(P)
  else
    Result := ExpandFileName(IncludeTrailingPathDelimiter(BasePath) + P);
end;

{ ===================== Определение формата ===================== }

class function TPlaylistManager.DetectFormat(const FileName: string): TPlaylistFormat;
var
  Ext: string;
  F: TextFile;
  Line: string;
begin
  Result := pfUnknown;
  Ext := LowerCase(ExtractFileExt(FileName));

  if (Ext = '.xspf') or (Ext = '.xml') then
    Exit(pfXSPF);

  if not FileExists(FileName) then
    Exit;

  AssignFile(F, FileName);
  {$I-}
  try
    Reset(F);
    if IOResult <> 0 then Exit;
    if not Eof(F) then
    begin
      ReadLn(F, Line);
      if Pos('ZX Spectrum Sound Chip Emulator', Line) > 0 then
        Result := pfZXSpectrumSCE
      else if (Pos('<?xml', Line) > 0) or (Pos('<playlist', Line) > 0) then
        Result := pfXSPF;
    end;
  finally
    {$I+}
    CloseFile(F);
  end;
end;

{ ===================== XSPF ===================== }

class function TPlaylistManager.LoadXSPF(const FileName: string;
  List: TZXTuneList; ResolvePaths: Boolean;
  Progress: TPlaylistProgress): TPlaylistLoadResult;

  function GetChildText(Parent: TDOMNode; const Name: string): string;
  var
    N: TDOMNode;
  begin
    Result := '';
    if not Assigned(Parent) then Exit;
    N := Parent.FindNode(Name);
    if Assigned(N) and Assigned(N.FirstChild) then
      Result := UTF8ToString(N.FirstChild.NodeValue);
  end;

  function GetExtensionProp(ExtNode: TDOMNode; const PropName: string): string;
  var
    P, V: TDOMNode;
  begin
    Result := '';
    if not Assigned(ExtNode) then Exit;
    P := ExtNode.FirstChild;
    while Assigned(P) do
    begin
      if (P.NodeName = 'property') and P.HasAttributes then
      begin
        V := P.Attributes.GetNamedItem('name');
        if Assigned(V) and (UTF8ToString(V.NodeValue) = PropName)
           and Assigned(P.FirstChild) then
        begin
          Result := UTF8ToString(P.FirstChild.NodeValue);
          Exit;
        end;
      end;
      P := P.NextSibling;
    end;
  end;

var
  Doc: TXMLDocument;
  TrackList, Track, Node: TDOMNode;
  Total, ProgressCount: Integer;
  Title, Author, Location, AType, Program_, Platform_: string;
  Details, FormatName: string;
  Duration: Int64;
  BasePath, ResolvedLocation: string;
  ExtNode: TDOMNode;
  sTmp, ArchivePart: string;
  TrackIndex: Integer;
begin
  Result.Success := False;
  Result.Format := pfXSPF;
  Result.TracksLoaded := 0;
  Result.BasePath := ExtractFileDir(ExpandFileName(FileName));
  BasePath := Result.BasePath;

  try
    ReadXMLFile(Doc, FileName);
  except
    on E: Exception do
    begin
      Result.ErrorMsg := 'XML parse error: ' + E.Message;
      Exit;
    end;
  end;

  try
    TrackList := Doc.DocumentElement.FindNode('trackList');
    if not Assigned(TrackList) then
    begin
      Result.ErrorMsg := 'No <trackList> found';
      Exit;
    end;

    Total := 0;
    Track := TrackList.FirstChild;
    while Assigned(Track) do
    begin
      if Track.NodeName = 'track' then Inc(Total);
      Track := Track.NextSibling;
    end;

    ProgressCount := 0;
    List.BeginUpdate;
    try
      Track := TrackList.FirstChild;
      while Assigned(Track) do
      begin
        if Track.NodeName = 'track' then
        begin
          Inc(ProgressCount);

          Title    := URLDecode(GetChildText(Track, 'title'));
          Author   := URLDecode(GetChildText(Track, 'creator'));
          Location := URLDecode(GetChildText(Track, 'location'));

          Duration := 0;
          sTmp := GetChildText(Track, 'duration');
          if sTmp <> '' then
            TryStrToInt64(sTmp, Duration);

          { Extension-поля. Type -> FormatName. Program/Platform сохраняем
            в Details, чтобы не терять данные из старого XSPF. }
          AType := ''; Program_ := ''; Platform_ := '';
          Node := Track.FirstChild;
          while Assigned(Node) do
          begin
            if Node.NodeName = 'extension' then
            begin
              ExtNode := Node;
              if AType = '' then
                AType := URLDecode(GetExtensionProp(ExtNode, 'Type'));
              if Program_ = '' then
                Program_ := URLDecode(GetExtensionProp(ExtNode, 'Program'));
              if Platform_ = '' then
                Platform_ := URLDecode(GetExtensionProp(ExtNode, 'Platform'));
            end;
            Node := Node.NextSibling;
          end;

          Details := '';
          if Program_ <> '' then
            Details := Details + Program_;
          if Platform_ <> '' then
          begin
            if Details <> '' then Details := Details + ' · ';
            Details := Details + Platform_;
          end;
          FormatName := AType;

          { ArchivePath в XSPF кодируется как "...|N". N — индекс подтрека. }
          ArchivePart := '';
          if Pos('|', Location) > 0 then
          begin
            ArchivePart := Copy(Location, Pos('|', Location) + 1, MaxInt);
            Location := Copy(Location, 1, Pos('|', Location) - 1);
          end;

          if not TryStrToInt(ArchivePart, TrackIndex) then
            TrackIndex := -1;

          if ResolvePaths and (Location <> '') then
            ResolvedLocation := ResolvePath(BasePath, Location)
          else
            ResolvedLocation := Location;

          if Title = '' then
            Title := ExtractFileName(ResolvedLocation);

          List.AddItem(Title, Author, FormatName, Details,
            ResolvedLocation, TrackIndex, Duration);
          Inc(Result.TracksLoaded);

          if Assigned(Progress) then
            Progress(List, ProgressCount, Total, FileName);
        end;
        Track := Track.NextSibling;
      end;
    finally
      List.EndUpdate;
    end;

    Result.Success := True;
  finally
    Doc.Free;
  end;
end;

{ ===================== ZX Spectrum SCE ===================== }

class function TPlaylistManager.LoadZXSpectrumSCE(const FileName: string;
  List: TZXTuneList; ResolvePaths: Boolean;
  Progress: TPlaylistProgress): TPlaylistLoadResult;
var
  F: TextFile;
  Line, CurrentPath: string;
  InBlock: Boolean;
  Attrs: TStringList;
  BasePath, ResolvedPath: string;
  i: Integer;
  Title, Author, AType, Details: string;
  DurationMs: Int64;
  ProgressCount: Integer;
  RawLine: RawByteString;

  procedure FlushTrack;
  var
    S, NameVal, AuthVal: string;
    A, B: Integer;
  begin
    if CurrentPath = '' then Exit;
    if ResolvePaths then
      ResolvedPath := ResolvePath(BasePath, CurrentPath)
    else
      ResolvedPath := CurrentPath;

    AuthVal := Attrs.Values['Author'];
    NameVal := Attrs.Values['Name'];

    Title := NameVal;
    Author := AuthVal;
    if (Author = '') and (Pos('/', NameVal) > 0) then
    begin
      A := Pos('/', NameVal);
      Title := Trim(Copy(NameVal, 1, A - 1));
      B := Pos('/', NameVal, A + 1);
      if B > 0 then
        Author := Trim(Copy(NameVal, A + 1, B - A - 1))
      else
        Author := Trim(Copy(NameVal, A + 1, MaxInt));
      Author := StringReplace(Author, '/', '', [rfReplaceAll]);
    end;

    DurationMs := 0;
    S := Attrs.Values['Time'];
    if S <> '' then
      DurationMs := StrToInt64Def(S, 0) * 1000;

    AType := Attrs.Values['Type'];
    if AType = '' then
      AType := UpperCase(ExtractFileExt(CurrentPath));

    if Title = '' then
      Title := ExtractFileName(CurrentPath);

    { В SCE нет подтреков — TrackIndex := -1.
      Details не заполняем (нечего взять из формата). }
    Details := '';

    List.AddItem(Title, Author, AType, Details,
      ResolvedPath, -1, DurationMs);
    Inc(Result.TracksLoaded);
    Inc(ProgressCount);
    if Assigned(Progress) then
      Progress(List, ProgressCount, -1, FileName);
  end;

begin
  Result.Success := False;
  Result.Format := pfZXSpectrumSCE;
  Result.TracksLoaded := 0;
  Result.BasePath := ExtractFileDir(ExpandFileName(FileName));
  BasePath := Result.BasePath;

  CurrentPath := '';
  InBlock := False;
  ProgressCount := 0;
  Attrs := TStringList.Create;
  Attrs.NameValueSeparator := '=';
  try
    AssignFile(F, FileName);
    {$I-}
    Reset(F);
    if IOResult <> 0 then
    begin
      Result.ErrorMsg := 'Cannot open file: ' + FileName;
      Exit;
    end;
    {$I+}
    try
      if not Eof(F) then
        ReadLn(F, RawLine);

      List.BeginUpdate;
      try
        while not Eof(F) do
        begin
          ReadLn(F, RawLine);
          Line := Trim(string(RawLine));
          if Line = '' then Continue;

          if Line = '<' then
          begin
            InBlock := True;
            Attrs.Clear;
          end
          else if Line = '>' then
          begin
            InBlock := False;
            FlushTrack;
            CurrentPath := '';
          end
          else if not InBlock then
          begin
            if CurrentPath <> '' then
              FlushTrack;
            CurrentPath := Line;
          end
          else
          begin
            i := Pos('=', Line);
            if i > 0 then
              Attrs.Values[Trim(Copy(Line, 1, i - 1))] :=
                Trim(Copy(Line, i + 1, MaxInt));
          end;
        end;

        if CurrentPath <> '' then
          FlushTrack;
      finally
        List.EndUpdate;
      end;

      Result.Success := True;
    except
      on E: Exception do
        Result.ErrorMsg := 'SCE parse error: ' + E.Message;
    end;
    CloseFile(F);
  finally
    Attrs.Free;
  end;
end;

{ ===================== Диспетчер ===================== }

class function TPlaylistManager.LoadTo(const FileName: string;
  List: TZXTuneList; ResolvePaths: Boolean;
  Progress: TPlaylistProgress): TPlaylistLoadResult;
begin
  case DetectFormat(FileName) of
    pfXSPF:          Result := LoadXSPF(FileName, List, ResolvePaths, Progress);
    pfZXSpectrumSCE: Result := LoadZXSpectrumSCE(FileName, List, ResolvePaths, Progress);
  else
    Result.Success := False;
    Result.Format := pfUnknown;
    Result.TracksLoaded := 0;
    Result.BasePath := '';
    Result.ErrorMsg := 'Unknown playlist format';
  end;
end;

{ ===================== Сохранение XSPF ===================== }

class function TPlaylistManager.SaveToXSPF(const FileName: string;
  List: TZXTuneList; const PlaylistName: string;
  RelativePaths: Boolean): Boolean;
var
  Doc: TXMLDocument;
  Root, Ext, TrackList, Track: TDOMNode;
  i, Count: Integer;
  PL: ICorePlayList;
  BasePath, RelPath: string;

  function AddElement(Parent: TDOMNode; const Name, Value: string): TDOMNode;
  begin
    Result := Doc.CreateElement(Name);
    Result.TextContent := UTF8String(Value);
    Parent.AppendChild(Result);
  end;

  function AddExtensionProp(Parent: TDOMNode;
    const PropName, PropValue: string): TDOMNode;
  begin
    Result := Doc.CreateElement('property');
    TDOMElement(Result).SetAttribute('name', UTF8String(PropName));
    Result.TextContent := UTF8String(PropValue);
    Parent.AppendChild(Result);
  end;

begin
  Result := False;
  if not Assigned(List) then Exit;

  BasePath := ExtractFileDir(ExpandFileName(FileName));
  Doc := TXMLDocument.Create;
  try
    Root := Doc.CreateElement('playlist');
    TDOMElement(Root).SetAttribute('version', '1');
    TDOMElement(Root).SetAttribute('xmlns', 'http://xspf.org/ns/0/');
    Doc.AppendChild(Root);

    Ext := Doc.CreateElement('extension');
    TDOMElement(Ext).SetAttribute('application', 'http://zxtune.googlecode.com');
    AddExtensionProp(Ext, 'zxtune.app.playlist.name', PlaylistName);
    AddExtensionProp(Ext, 'zxtune.app.playlist.version', '1');
    Root.AppendChild(Ext);

    TrackList := Doc.CreateElement('trackList');
    Root.AppendChild(TrackList);

    Count := List.Count;
    for i := 0 to Count - 1 do
    begin
      PL := List.GetPlayList(i);
      if not Assigned(PL) then Continue;

      Track := Doc.CreateElement('track');

      RelPath := PL.Path;
      if RelativePaths then
      begin
        try
          RelPath := ExtractRelativePath(
            IncludeTrailingPathDelimiter(BasePath), PL.Path);
        except
          RelPath := PL.Path;
        end;
      end;
      RelPath := StringReplace(RelPath, PathDelim, '/', [rfReplaceAll]);
      { TrackIndex кодируется как "path|N", только если он задан. }
      if PL.TrackIndex >= 0 then
        RelPath := RelPath + '|' + IntToStr(PL.TrackIndex);

      AddElement(Track, 'location', URLEncode(RelPath));
      if PL.Author <> '' then
        AddElement(Track, 'creator', URLEncode(PL.Author));
      if PL.Title <> '' then
        AddElement(Track, 'title', URLEncode(PL.Title));
      if PL.DurationMs > 0 then
        AddElement(Track, 'duration', IntToStr(PL.DurationMs));

      Ext := Doc.CreateElement('extension');
      TDOMElement(Ext).SetAttribute('application', 'http://zxtune.googlecode.com');
      if PL.FormatName <> '' then
        AddExtensionProp(Ext, 'Type', URLEncode(PL.FormatName));
      if PL.Details <> '' then
        AddExtensionProp(Ext, 'Details', URLEncode(PL.Details));
      Track.AppendChild(Ext);

      TrackList.AppendChild(Track);
    end;

    WriteXMLFile(Doc, FileName);
    Result := True;
  finally
    Doc.Free;
  end;
end;

end.
