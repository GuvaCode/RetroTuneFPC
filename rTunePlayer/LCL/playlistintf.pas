unit PlayListIntf;

{$mode delphi}

interface

uses
  SysUtils,
  Retrotune.Decoder;

type
  { ICorePlayList — плоская запись одного трека из TTuneInfo.
    Один ICorePlayList = один подтрек (или единственный трек файла). }
  ICorePlayList = interface
  ['{8F235DB8-56FD-4538-9020-4B7E37F4C98B}']
    function GetTitle: string;
    function GetAuthor: string;
    function GetFormatName: string;
    function GetDetails: string;
    function GetPath: string;
    function GetTrackIndex: Integer;
    function GetDurationMs: Int64;

    property Title: string read GetTitle;
    property Author: string read GetAuthor;
    property FormatName: string read GetFormatName;
    property Details: string read GetDetails;
    property Path: string read GetPath;
    property TrackIndex: Integer read GetTrackIndex;
    property DurationMs: Int64 read GetDurationMs;
  end;

  TCorePlayListList = array of ICorePlayList;

  TCorePlayListCompare = function(constref A, B: ICorePlayList): Integer;

const
  tagTitle = 0;
  tagAuthor = tagTitle + 1;
  tagFormat = tagAuthor + 1;
  tagDuration = tagFormat + 1;

function NewCorePlayList(const ATitle, AAuthor, AFormatName, ADetails,
  APath: string; ATrackIndex: Integer; ADurationMs: Int64): ICorePlayList;

{ Единственный способ создать элемент из TTuneInfo.
  Заголовок: TrackNames[i] -> "file #N" -> Info.Title -> имя файла.
  Длительность: TrackDurations[i] (сек) -> мс. }
function NewCorePlayListFromInfo(const APath: string;
  const Info: TTuneInfo; ATrackIndex: Integer): ICorePlayList;

function CorePlayListCompare(Tag: Integer): TCorePlayListCompare;

implementation

type
  TCorePlayList = class(TInterfacedObject, ICorePlayList)
  private
    FTitle: string;
    FAuthor: string;
    FFormatName: string;
    FDetails: string;
    FPath: string;
    FTrackIndex: Integer;
    FDurationMs: Int64;
  public
    constructor Create(const ATitle, AAuthor, AFormatName, ADetails,
      APath: string; ATrackIndex: Integer; ADurationMs: Int64);
    function GetTitle: string;
    function GetAuthor: string;
    function GetFormatName: string;
    function GetDetails: string;
    function GetPath: string;
    function GetTrackIndex: Integer;
    function GetDurationMs: Int64;
  end;

constructor TCorePlayList.Create(const ATitle, AAuthor, AFormatName, ADetails,
  APath: string; ATrackIndex: Integer; ADurationMs: Int64);
begin
  inherited Create;
  FTitle := ATitle;
  FAuthor := AAuthor;
  FFormatName := AFormatName;
  FDetails := ADetails;
  FPath := APath;
  FTrackIndex := ATrackIndex;
  FDurationMs := ADurationMs;
end;

function TCorePlayList.GetTitle: string;        begin Result := FTitle; end;
function TCorePlayList.GetAuthor: string;       begin Result := FAuthor; end;
function TCorePlayList.GetFormatName: string;   begin Result := FFormatName; end;
function TCorePlayList.GetDetails: string;      begin Result := FDetails; end;
function TCorePlayList.GetPath: string;         begin Result := FPath; end;
function TCorePlayList.GetTrackIndex: Integer;  begin Result := FTrackIndex; end;
function TCorePlayList.GetDurationMs: Int64;    begin Result := FDurationMs; end;

function NewCorePlayList(const ATitle, AAuthor, AFormatName, ADetails,
  APath: string; ATrackIndex: Integer; ADurationMs: Int64): ICorePlayList;
begin
  Result := TCorePlayList.Create(ATitle, AAuthor, AFormatName, ADetails,
    APath, ATrackIndex, ADurationMs);
end;

function NewCorePlayListFromInfo(const APath: string;
  const Info: TTuneInfo; ATrackIndex: Integer): ICorePlayList;
var
  Title: string;
  DurMs: Int64;
begin
  if (ATrackIndex >= 0) and (ATrackIndex < Length(Info.TrackNames)) and
     (Info.TrackNames[ATrackIndex] <> '') then
    Title := Info.TrackNames[ATrackIndex]
  else if Info.TrackCount > 1 then
    Title := ExtractFileName(APath) + ' #' + IntToStr(ATrackIndex + 1)
  else
    Title := Info.Title;

  if Title = '' then
    Title := ExtractFileName(APath);

  DurMs := 0;
  if (ATrackIndex >= 0) and (ATrackIndex < Length(Info.TrackDurations)) and
     (Info.TrackDurations[ATrackIndex] > 0) then
    DurMs := Round(Info.TrackDurations[ATrackIndex] * 1000);

  Result := TCorePlayList.Create(Title, Info.Artist, Info.FormatName,
    Info.Details, APath, ATrackIndex, DurMs);
end;

function SortByTitle(constref A, B: ICorePlayList): Integer;
begin
  Result := CompareText(A.Title, B.Title);
end;

function SortByAuthor(constref A, B: ICorePlayList): Integer;
begin
  Result := CompareText(A.Author, B.Author);
  if Result = 0 then Result := SortByTitle(A, B);
end;

function SortByFormat(constref A, B: ICorePlayList): Integer;
begin
  Result := CompareText(A.FormatName, B.FormatName);
  if Result = 0 then Result := SortByTitle(A, B);
end;

function SortByDuration(constref A, B: ICorePlayList): Integer;
begin
  if A.DurationMs < B.DurationMs then Result := -1
  else if A.DurationMs > B.DurationMs then Result := 1
  else Result := SortByTitle(A, B);
end;

function CorePlayListCompare(Tag: Integer): TCorePlayListCompare;
begin
  case Tag of
    tagTitle:    Result := SortByTitle;
    tagAuthor:   Result := SortByAuthor;
    tagFormat:   Result := SortByFormat;
    tagDuration: Result := SortByDuration;
  else
    Result := SortByTitle;
  end;
end;

end.
