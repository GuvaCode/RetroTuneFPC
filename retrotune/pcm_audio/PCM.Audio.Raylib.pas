unit PCM.Audio.Raylib;
{$mode Delphi}
{$modeswitch inlinevars}
{$modeswitch typehelpers}

{$IF not Defined(PCM_AUDIO_RAYLIB)}
  {$MESSAGE FATAL 'PCM.Audio.Raylib requires PCM_AUDIO_RAYLIB define'}
{$ENDIF}

interface

uses
  SysUtils, Classes, SyncObjs,
  raylib, // модуль биндингов raylib
  PCM.Audio.Backend;

type
  { Реализация бэкенда поверх raylib AudioStream + колбэк. }
  TPCMAudioBackendRaylib = class(TInterfacedObject, IPCMAudioBackend)
  private
    FFormat: TPCMAudioFormat;
    FStream: TAudioStream;
    FLock: TCriticalSection;

    // Ring buffer of SmallInt samples. Interleaved stereo/mono.
    FBuffer: array of SmallInt;
    FCapacity: Integer;   // всего сэмплов в буфере
    FReadPos: Integer;    // позиция чтения (в сэмплах)
    FWritePos: Integer;   // позиция записи (в сэмплах)
    FQueuedSamples: Integer;

    FSubmitted: UInt64;
    FDropped: UInt64;
    FClears: Cardinal;
    FPlayed: UInt64;      // сколько сэмплов реально ушло в raylib из колбэка
    FError: string;
    FDeviceOpen: Boolean;

    procedure OpenStream;
    procedure CloseStream;
    procedure PushSamples(const Samples: array of SmallInt; Count: Integer);
    function  PopSamples(Dest: PSmallInt; MaxCount: Integer): Integer;
    procedure AudioCallback(BufferData: Pointer; Frames: Cardinal);
  public
    constructor Create(const AFormat: TPCMAudioFormat);
    destructor Destroy; override;
  public { IPCMAudioBackend }
    procedure Clear;
    procedure Submit(const Samples: array of SmallInt; Count: Integer);
    function  QueueState: TPCMAudioQueueState;
    function  GetError: string;
  end;

implementation

{ ---- raylib callback trampoline ---- }

// raylib ожидает cdecl-совместимую процедуру. Классовый метод через
// указатель на метод не гарантированно совместим, поэтому используем
// глобальный указатель на текущий экземпляр. Один поток — один бэкенд.
var
  GCallbackTarget: TPCMAudioBackendRaylib = nil;

procedure RaylibAudioCallback(BufferData: Pointer; Frames: Cardinal); cdecl;
begin
  if GCallbackTarget <> nil then
    GCallbackTarget.AudioCallback(BufferData, Frames);
end;

{ TPCMAudioBackendRaylib }

constructor TPCMAudioBackendRaylib.Create(const AFormat: TPCMAudioFormat);
begin
  inherited Create;


  AFormat.Validate;
  FFormat := AFormat;
  FLock := TCriticalSection.Create;

  // Ёмкость очереди: BlockCount блоков.
  FCapacity := FFormat.BlockCount * FFormat.BlockFrames * FFormat.Channels;
  SetLength(FBuffer, FCapacity);
  FReadPos := 0;
  FWritePos := 0;
  FQueuedSamples := 0;

  OpenStream;
end;

destructor TPCMAudioBackendRaylib.Destroy;
begin
  CloseStream;
  FLock.Free;
  inherited;
end;

procedure TPCMAudioBackendRaylib.OpenStream;
begin
  try
    // sampleSize = 16 бит, channels — как в формате.
    FStream := LoadAudioStream(FFormat.SampleRate, 16, FFormat.Channels);
    if not IsAudioStreamValid(FStream) then
    begin
      FError := 'raylib: LoadAudioStream failed';
      FDeviceOpen := False;
      Exit;
    end;

    GCallbackTarget := Self;
    SetAudioStreamCallback(FStream, @RaylibAudioCallback);
    SetAudioStreamVolume(FStream, 1.0);
    PlayAudioStream(FStream);
    FDeviceOpen := True;
  except
    on E: Exception do
    begin
      FError := 'raylib: ' + E.Message;
      FDeviceOpen := False;
    end;
  end;
end;

procedure TPCMAudioBackendRaylib.CloseStream;
begin
  if FDeviceOpen then
  begin
    // Сначала снимаем колбэк, чтобы не поймать обращение к уже убитому объекту.
    GCallbackTarget := nil;
    StopAudioStream(FStream);
    SetAudioStreamCallback(FStream, nil);
    UnloadAudioStream(FStream);
    FStream := Default(TAudioStream);
    FDeviceOpen := False;
  end;
end;

procedure TPCMAudioBackendRaylib.PushSamples(const Samples: array of SmallInt; Count: Integer);
var
  I, Free: Integer;
begin
  // Count — количество сэмплов (уже interleaved).
  if Count <= 0 then Exit;

  Free := FCapacity - FQueuedSamples;
  if Count > Free then
  begin
    Inc(FDropped, Count - Free);
    Count := Free;
  end;

  for I := 0 to Count - 1 do
  begin
    FBuffer[FWritePos] := Samples[I];
    FWritePos := (FWritePos + 1) mod FCapacity;
  end;
  Inc(FQueuedSamples, Count);
end;

function TPCMAudioBackendRaylib.PopSamples(Dest: PSmallInt; MaxCount: Integer): Integer;
var
  I: Integer;
begin
  Result := 0;
  if (MaxCount <= 0) or (FQueuedSamples = 0) then Exit;

  if MaxCount > FQueuedSamples then
    MaxCount := FQueuedSamples;

  for I := 0 to MaxCount - 1 do
  begin
    Dest^ := FBuffer[FReadPos];
    Inc(Dest);
    FReadPos := (FReadPos + 1) mod FCapacity;
  end;
  Dec(FQueuedSamples, MaxCount);
  Result := MaxCount;
end;

procedure TPCMAudioBackendRaylib.AudioCallback(BufferData: Pointer; Frames: Cardinal);
var
  NeedSamples, Got: Integer;
begin
  // raylib вызывает колбэк в аудио-потоке. Держим критическую секцию коротко.
  NeedSamples := Integer(Frames) * FFormat.Channels;
  if NeedSamples <= 0 then Exit;

  FLock.Acquire;
  try
    Got := PopSamples(PSmallInt(BufferData), NeedSamples);
    Inc(FPlayed, Got);
    // Недостающее — тишина (raylib сам не обнуляет, обнуляем вручную).
    if Got < NeedSamples then
      FillChar((PByte(BufferData) + Got * SizeOf(SmallInt))^,
               (NeedSamples - Got) * SizeOf(SmallInt), 0);
  finally
    FLock.Release;
  end;
end;

procedure TPCMAudioBackendRaylib.Clear;
begin
  FLock.Acquire;
  try
    FReadPos := 0;
    FWritePos := 0;
    FQueuedSamples := 0;
    FClears := (FClears + 1) and $FFFFFFFF;
  finally
    FLock.Release;
  end;
end;

procedure TPCMAudioBackendRaylib.Submit(const Samples: array of SmallInt; Count: Integer);
begin
  if (Count < 0) or (Count > FFormat.BlockFrames) or
     (Count * FFormat.Channels > Length(Samples)) then
    raise EArgumentOutOfRangeException.Create('Invalid audio frame count');

  if Count = 0 then Exit;

  if not FDeviceOpen then
  begin
    Inc(FDropped, Count * FFormat.Channels);
    Exit;
  end;

  FLock.Acquire;
  try
    // Samples — interleaved, Count — кадров; в очередь кладём сэмплы.
    PushSamples(Samples, Count * FFormat.Channels);
  finally
    FLock.Release;
  end;

  Inc(FSubmitted, Count * FFormat.Channels);
end;

function TPCMAudioBackendRaylib.QueueState: TPCMAudioQueueState;
begin
  Result := Default(TPCMAudioQueueState);
  FLock.Acquire;
  try
    Result.QueuedBlocks :=
      (FQueuedSamples + (FFormat.BlockFrames * FFormat.Channels) - 1)
      div (FFormat.BlockFrames * FFormat.Channels);

    Result.PlayedSamples := Cardinal(FPlayed and $FFFFFFFF);
    Result.PositionKnown := True;

    Result.SubmittedSamples := FSubmitted;
    Result.DroppedSamples := FDropped;
    Result.Clears := FClears;
    Result.DeviceOpen := FDeviceOpen;
  finally
    FLock.Release;
  end;
end;

function TPCMAudioBackendRaylib.GetError: string;
begin
  Result := FError;
end;

end.
