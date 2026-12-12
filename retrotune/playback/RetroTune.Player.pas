unit RetroTune.Player;
{$mode Delphi}{$H+}
interface

uses
  Classes, SysUtils, SyncObjs, RetroTune.Decoder,
  RetroTune.Spectrum, PCM.Audio;

type
  TTuneAudioFactory = reference to function(const Format: TPCMAudioFormat): TPCMAudio;

  TTunePlayerState = (Stopped, Playing, Paused, Finished);

  TTunePlayerStatus = record
    State: TTunePlayerState;
    Track: Integer;
    Seconds, DurationSeconds: Double;
    Seeking: Boolean;
    Loop: Boolean; // <-- Добавлено для сохранения состояния цикла
    Error: string;
  end;

  // The worker owns the decoder and PCM device. The UI sends commands only;
  // no UI object or queued callback is retained by this thread.

  { TTunePlayer }

  TTunePlayer = class(TThread)
  private
    FDecoder: ITuneDecoder;
    FAudioFactory: TTuneAudioFactory;
    FInfo: TTuneInfo;
    FLock: TCriticalSection;
    FWake: TEvent;
    FStatus: TTunePlayerStatus;
    FGeneration: UInt64;
    FVolume: Integer;
    FSeekSeconds: Double;
    FStarted: Boolean;
    FPCMWindow: TTunePCMWindow;
    FStereoWindow: TTuneStereoWindow;
    FPCMPosition: Integer;
    FTrackLoop: Boolean; // <-- Добавлено

    function MoveDecoder(Track: Integer; Seconds: Double; Generation: UInt64; out Actual: Double): Boolean;
    procedure SetTrackDuration;
    procedure ClearVisualization;
    procedure SetFailure(const MessageText: string);
  protected
    procedure Execute; override;
  public
    constructor Create(const Decoder: ITuneDecoder; const AudioFactory: TTuneAudioFactory = nil);
    destructor Destroy; override;
    procedure Play;
    procedure Pause;
    procedure Stop;
    procedure SelectTrack(Index: Integer);
    procedure Seek(Seconds: Double);
    procedure RestorePlayback(const Previous: TTunePlayerStatus);
    procedure SetVolume(Percent: Integer);
    function GetVolume: Integer;
    function Status: TTunePlayerStatus;
    procedure GetVisualization(out Samples: TTunePCMWindow; out SampleRate: Integer);
    // Atomic chronological L/R snapshot. Mono sources are duplicated.
    procedure GetStereoVisualization(out Samples: TTuneStereoWindow; out SampleRate: Integer);
    procedure SetTrackLoop(Value: Boolean); // <-- Добавлено
    property TrackLoop: Boolean read FTrackLoop write SetTrackLoop; // <-- Добавлено
  end;

implementation

uses
  Math;

constructor TTunePlayer.Create(const Decoder: ITuneDecoder; const AudioFactory: TTuneAudioFactory);
begin
  // TThread.AfterConstruction starts it only after all fields are initialized.
  inherited Create(False);
  FreeOnTerminate := False;
  if Decoder = nil then
    raise EArgumentNilException.Create('Decoder is required');

  FDecoder := Decoder;
  FAudioFactory := AudioFactory;
  FInfo := Decoder.GetInfo;
  if (FInfo.TrackCount < 1) or (FInfo.DefaultTrack < 0) or (FInfo.DefaultTrack >= FInfo.TrackCount) then
    raise EArgumentException.Create('Invalid decoder track information');

  FTrackLoop := True; // <-- Добавлено: по умолчанию треки зациклены
  FLock := TCriticalSection.Create;
  FWake := TEvent.Create(nil, False, False, '');
  FStatus.Track := FInfo.DefaultTrack;
  SetTrackDuration;
  FStatus.State := TTunePlayerState.Stopped;
  FVolume := 80;
  FStarted := True;
end;

destructor TTunePlayer.Destroy;
begin
  Terminate;
  if FWake <> nil then
    FWake.SetEvent;
  if FStarted then
    WaitFor;
  FDecoder := nil;
  FWake.Free;
  FLock.Free;
  inherited;
end;

procedure TTunePlayer.Play;
begin
  FLock.Acquire;
  try
    if FStatus.State in [TTunePlayerState.Stopped, TTunePlayerState.Finished] then
    begin
      Inc(FGeneration);
      FStatus.Seconds := 0;
      FSeekSeconds := 0;
      FStatus.Seeking := False;
      ClearVisualization;
    end;
    FStatus.Error := '';
    FStatus.State := TTunePlayerState.Playing;
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

procedure TTunePlayer.Pause;
begin
  FLock.Acquire;
  try
    if FStatus.State = TTunePlayerState.Playing then
      FStatus.State := TTunePlayerState.Paused;
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

procedure TTunePlayer.Stop;
begin
  FLock.Acquire;
  try
    FStatus.State := TTunePlayerState.Stopped;
    FStatus.Seconds := 0;
    FSeekSeconds := 0;
    FStatus.Seeking := False;
    ClearVisualization;
    Inc(FGeneration);
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

procedure TTunePlayer.SelectTrack(Index: Integer);
begin
  if (Index < 0) or (Index >= FInfo.TrackCount) then
    raise EArgumentOutOfRangeException.Create('Invalid track');
  FLock.Acquire;
  try
    FStatus.Track := Index;
    SetTrackDuration;
    ClearVisualization;
    FStatus.Seconds := 0;
    FSeekSeconds := 0;
    FStatus.Seeking := False;
    FStatus.Error := '';
    Inc(FGeneration);
    if FStatus.State = TTunePlayerState.Finished then
      FStatus.State := TTunePlayerState.Stopped;
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

procedure TTunePlayer.RestorePlayback(const Previous: TTunePlayerStatus);
begin
  if (Previous.Track < 0) or (Previous.Track >= FInfo.TrackCount) then
    raise EArgumentOutOfRangeException.Create('Invalid track');
  if IsNan(Previous.Seconds) or IsInfinite(Previous.Seconds) or
    (Previous.Seconds < 0) or (Previous.Seconds > 86400) then
    raise EArgumentOutOfRangeException.Create('Invalid playback position');
  // Restore all commands together, before the worker can play the new decoder.
  FLock.Acquire;
  try
    FStatus.Track := Previous.Track;
    SetTrackDuration;
    FSeekSeconds := Previous.Seconds;
    if FStatus.DurationSeconds >= 0 then
      FSeekSeconds := Min(FSeekSeconds, FStatus.DurationSeconds);
    FStatus.Seconds := FSeekSeconds;
    FStatus.State := Previous.State;
    FStatus.Seeking := Previous.State <> TTunePlayerState.Stopped;
    FTrackLoop := Previous.Loop; // <-- Добавлено восстановление состояния цикла
    FStatus.Error := '';
    ClearVisualization;
    Inc(FGeneration);
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

procedure TTunePlayer.SetTrackDuration;
begin
  FStatus.DurationSeconds := -1;
  if FStatus.Track < Length(FInfo.TrackDurations) then
    FStatus.DurationSeconds := FInfo.TrackDurations[FStatus.Track];
end;

procedure TTunePlayer.Seek(Seconds: Double);
begin
  if IsNan(Seconds) or IsInfinite(Seconds) or (Seconds < 0) or (Seconds > 86400) then
    raise EArgumentOutOfRangeException.Create('Invalid playback position');
  FLock.Acquire;
  try
    if FStatus.DurationSeconds >= 0 then
      Seconds := Min(Seconds, FStatus.DurationSeconds);
    FSeekSeconds := Seconds;
    FStatus.Seconds := Seconds;
    FStatus.Seeking := True;
    FStatus.Error := '';
    if FStatus.State in [TTunePlayerState.Stopped, TTunePlayerState.Finished] then
      FStatus.State := TTunePlayerState.Paused;
    ClearVisualization;
    Inc(FGeneration);
  finally
    FLock.Release;
  end;
  FWake.SetEvent;
end;

// CHANGED: delegates the whole seek to ITuneDecoder.SeekTo. The decoder
// chooses the fast path (VGM: silent command drain) or a generic fallback
// (DefaultSeekTo via Render). No per-block locking or discard buffers here.
function TTunePlayer.MoveDecoder(Track: Integer; Seconds: Double;
  Generation: UInt64; out Actual: Double): Boolean;
begin
  Result := False;
  Actual := 0;

  FDecoder.SelectTrack(Track);
  Actual := FDecoder.SeekTo(Seconds);

  FLock.Acquire;
  try
    Result := FGeneration = Generation;
  finally
    FLock.Release;
  end;
end;

procedure TTunePlayer.SetVolume(Percent: Integer);
begin
  if (Percent < 0) or (Percent > 100) then
    raise EArgumentOutOfRangeException.Create('Volume must be between 0 and 100');

  FLock.Acquire;
  try
    FVolume := Percent;
  finally
    FLock.Release;
  end;
end;

function TTunePlayer.GetVolume: Integer;
begin
  FLock.Acquire;
  try
    Result := FVolume;
  finally
    FLock.Release;
  end;
end;

function TTunePlayer.Status: TTunePlayerStatus;
begin
  FLock.Acquire;
  try
    Result := FStatus;
  finally
    FLock.Release;
  end;
end;

procedure TTunePlayer.ClearVisualization;
begin
  // Called while FLock is held.
  FillChar(FPCMWindow, SizeOf(FPCMWindow), 0);
  FStereoWindow := Default(TTuneStereoWindow);
  FPCMPosition := 0;
end;

procedure TTunePlayer.GetVisualization(out Samples: TTunePCMWindow; out SampleRate: Integer);
var I: Integer;
begin
  FLock.Acquire;
  try
    SampleRate := FInfo.SampleRate;
    for I := 0 to TuneFFTSize - 1 do
      Samples[I] := FPCMWindow[(FPCMPosition + I) mod TuneFFTSize];
  finally
    FLock.Release;
  end;
end;

procedure TTunePlayer.GetStereoVisualization(out Samples: TTuneStereoWindow; out SampleRate: Integer);
var I, At: Integer;
begin
  FLock.Acquire;
  try
    SampleRate := FInfo.SampleRate;
    for I := 0 to TuneFFTSize - 1 do
    begin
      At := (FPCMPosition + I) mod TuneFFTSize;
      Samples.Left[I] := FStereoWindow.Left[At];
      Samples.Right[I] := FStereoWindow.Right[At];
    end;
  finally
    FLock.Release;
  end;
end;

procedure TTunePlayer.SetTrackLoop(Value: Boolean);
begin
  FLock.Acquire;
  try
    FTrackLoop := Value;
  finally
    FLock.Release;
  end;
end;

procedure TTunePlayer.SetFailure(const MessageText: string);
begin
  FLock.Acquire;
  try
    FStatus.Error := MessageText;
    FStatus.State := TTunePlayerState.Stopped;
  finally
    FLock.Release;
  end;
end;

procedure TTunePlayer.Execute;
const
  BlockFrames = 1024;
  BufferedSeconds = 0.12;
  MaxQueueBlocks = 8;
var
  Audio: TPCMAudio;
  AudioFormat: TPCMAudioFormat;
  Samples: TArray<SmallInt>;
  Current: TTunePlayerStatus;
  Generation, AppliedGeneration: UInt64;
  Volume, Count, I, Channel, Sum, QueueLimit: Integer;
  HaveGeneration, WasPlaying, AtEnd, PendingBlock, DevicePaused: Boolean;
  Target, Actual: Double;
begin
  Audio := nil;
  try
    AudioFormat.SampleRate := FInfo.SampleRate;
    AudioFormat.Channels := FInfo.Channels;
    AudioFormat.BlockFrames := BlockFrames;
    AudioFormat.BlockCount := MaxQueueBlocks;

    // Создаём Audio ОДИН РАЗ до цикла, чтобы не пересоздавать
    // устройство на каждом блоке при временных ошибках Submit.
    if Assigned(FAudioFactory) then
      Audio := FAudioFactory(AudioFormat)
    else
      Audio := TPCMAudio.Create(AudioFormat);
    //  Audio := TPCMAudio.Create(AudioFormat, TPCMAudioBackendKind.DirectSound);


    //if (Audio.Error <> '') or not Audio.QueueState.DeviceOpen then
    //  raise EInvalidOpException.Create('PCM audio device: ' + Audio.Error);

    QueueLimit := EnsureRange(Ceil(FInfo.SampleRate * BufferedSeconds / BlockFrames),
      2, MaxQueueBlocks - 1);
    SetLength(Samples, BlockFrames * FInfo.Channels);
    HaveGeneration := False;
    WasPlaying := False;
    AtEnd := False;
    PendingBlock := False;
    Count := 0;
    DevicePaused := False;
    AppliedGeneration := 0;

    while not Terminated do
    begin
      FLock.Acquire;
      try
        Current := FStatus;
        Generation := FGeneration;
        Volume := FVolume;
        Target := FSeekSeconds;
      finally
        FLock.Release;
      end;

      if Current.State = TTunePlayerState.Stopped then
      begin
        if WasPlaying or HaveGeneration or DevicePaused then
        begin
          Audio.Clear;
          if DevicePaused then
            Audio.SetPaused(False);
        end;
        DevicePaused := False;
        PendingBlock := False;
        WasPlaying := False;
        HaveGeneration := False;
        FWake.WaitFor(50);
        Continue;
      end;

      try
        if not HaveGeneration or (AppliedGeneration <> Generation) then
        begin
          Audio.Clear;
          PendingBlock := False;
          if not MoveDecoder(Current.Track, Target, Generation, Actual) then
            Continue;
          FLock.Acquire;
          try
            if FGeneration <> Generation then
              Continue;
            FStatus.Seconds := Actual;
            FStatus.Seeking := False;
          finally
            FLock.Release;
          end;
          AppliedGeneration := Generation;
          HaveGeneration := True;
          AtEnd := False;
        end;

        if Current.State <> TTunePlayerState.Playing then
        begin
          if WasPlaying and not DevicePaused then
            DevicePaused := Audio.SetPaused(True);
          WasPlaying := False;
          FWake.WaitFor(50);
          Continue;
        end;

        if DevicePaused then
        begin
          if not Audio.SetPaused(False) then
            raise EInvalidOpException.Create('PCM audio device could not resume');
          DevicePaused := False;
        end;
        WasPlaying := True;

        if AtEnd then
        begin
          if Audio.QueueState.QueuedBlocks = 0 then
          begin
            FLock.Acquire;
            try
              if (FGeneration = Generation) and (FStatus.State = TTunePlayerState.Playing) then
              begin
                FStatus.State := TTunePlayerState.Finished;
                if FStatus.DurationSeconds < 0 then
                  FStatus.DurationSeconds := FStatus.Seconds;
              end;
            finally
              FLock.Release;
            end;
          end;
          FWake.WaitFor(5);
          Continue;
        end;

        if Audio.QueueState.QueuedBlocks >= QueueLimit then
        begin
          FWake.WaitFor(5);
          Continue;
        end;

        if not PendingBlock then
        begin
          Count := FDecoder.Render(Samples, BlockFrames);
          if (Count < 0) or (Count > BlockFrames) then
            raise EInvalidOpException.Create('Decoder returned an invalid PCM frame count');
          for I := 0 to Count * FInfo.Channels - 1 do
            Samples[I] := (Integer(Samples[I]) * Volume) div 100;
          PendingBlock := True;
        end;

        FLock.Acquire;
        try
          if (FGeneration = Generation) and (FStatus.State = TTunePlayerState.Playing) then
          begin
            PendingBlock := False;
            if Count = 0 then
              AtEnd := True
            else
            begin
              Audio.Submit(Samples, Count);
              for I := 0 to Count - 1 do
              begin
                Sum := 0;
                for Channel := 0 to FInfo.Channels - 1 do
                  Inc(Sum, Samples[I * FInfo.Channels + Channel]);
                FPCMWindow[FPCMPosition] := Sum / (32768.0 * FInfo.Channels);
                FStereoWindow.Left[FPCMPosition] := Samples[I * FInfo.Channels] / 32768.0;
                if FInfo.Channels > 1 then
                  FStereoWindow.Right[FPCMPosition] := Samples[I * FInfo.Channels + 1] / 32768.0
                else
                  FStereoWindow.Right[FPCMPosition] := FStereoWindow.Left[FPCMPosition];
                FPCMPosition := (FPCMPosition + 1) mod TuneFFTSize;
              end;

              FStatus.Seconds := FStatus.Seconds + Count / FInfo.SampleRate;

              if FStatus.DurationSeconds > 0 then
              begin
                if not FTrackLoop and (FStatus.Seconds >= FStatus.DurationSeconds) then
                begin
                  FStatus.Seconds := FStatus.DurationSeconds;
                  FStatus.State := TTunePlayerState.Finished;
                end
                else if FTrackLoop and (FStatus.Seconds >= FStatus.DurationSeconds) then
                begin
                  FStatus.Seconds := FStatus.Seconds - FStatus.DurationSeconds;
                end;
              end;
            end;
          end;
        finally
          FLock.Release;
        end;
      except
        on E: Exception do
        begin
          WriteLn('Execute error: ', E.ClassName, ': ', E.Message);
          // НЕ освобождаем Audio — устройство живёт до конца Execute.
          // Иначе на каждом блоке будет пересоздание и замедление.
          if Audio <> nil then
            Audio.Clear;
          DevicePaused := False;
          PendingBlock := False;
          WasPlaying := False;
          HaveGeneration := False;
          FLock.Acquire;
          try
            if FGeneration = Generation then
            begin
              FStatus.Error := E.Message;
              FStatus.Seeking := False;
              FStatus.State := TTunePlayerState.Stopped;
            end;
          finally
            FLock.Release;
          end;
        end;
      end;
    end;
  except
    on E: Exception do
      SetFailure(E.Message);
  end;
  Audio.Free;
end;

end.
