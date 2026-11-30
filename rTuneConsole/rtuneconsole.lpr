program rtuneconsole;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads, cmem,{$ENDIF}
  DynLibs,
  Classes, SysUtils,
  RetroTune.Decoder,
  RetroTune.Player,
  // Регистрация декодеров
  RetroTune.Decoder.AHX,
  RetroTune.Decoder.AYDumps,
  RetroTune.Decoder.Containers,
  RetroTune.Decoder.Digital,
  RetroTune.Decoder.DSF,
  RetroTune.Decoder.GBS,
  RetroTune.Decoder.VGM,
  RetroTune.Decoder.GYM,
  RetroTune.Decoder.HES,
  RetroTune.Decoder.KSS,
  RetroTune.Decoder.NSF,
  RetroTune.Decoder.NSFe,
  RetroTune.Decoder.OPLDumps,
  RetroTune.Decoder.ProTracker,
  RetroTune.Decoder.PT3,
  RetroTune.Decoder.SAA,
  RetroTune.Decoder.SID,
  RetroTune.Decoder.SPC,
  RetroTune.Decoder.TRDOS,
  RetroTune.Decoder.TurboFM,
  RetroTune.Decoder.XM,
  RetroTune.Decoder.ZXTrackers,
  RetroTune.Decoder.MIDI,
  RetroTune.Decoder.Furnace;

procedure PrintHelp;
begin
  WriteLn('Usage: retrotune-console <file> [track] [seconds] [loop:0|1]');
  WriteLn('  <file>    - путь к треку');
  WriteLn('  [track]   - номер трека (0-based), по умолчанию default');
  WriteLn('  [seconds] - играть N секунд (0 = до конца), по умолчанию 0');
  WriteLn('  [loop]    - 1 зацикливать, 0 не зацикливать, по умолчанию 1');
end;

function ParseIntDef(const S: string; Def: Integer): Integer;
begin
  if S = '' then
    Exit(Def);
  if not TryStrToInt(S, Result) then
    Result := Def;
end;

function FormatTime(Sec: Double): string;
begin
  Result := Format('%d:%02d', [Trunc(Sec) div 60, Trunc(Sec) mod 60]);
end;

var
  FileName, Ext: string;
  Data: TBytes;
  Decoder: ITuneDecoder;
  Info: TTuneInfo;
  Player: TTunePlayer;
  TrackIdx, MaxSec, LoopFlag: Integer;
  Status: TTunePlayerStatus;
  StartTick: QWord;
  LastPaint: QWord;
  Elapsed: Double;
  ExitCode: Integer;

begin
  ExitCode := 0;

  if (ParamCount < 1) or (ParamStr(1) = '-h') or (ParamStr(1) = '--help') then
  begin
    PrintHelp;
    Halt(0);
  end;

  FileName := ParamStr(1);
  TrackIdx := ParseIntDef(ParamStr(2), -1);
  MaxSec   := ParseIntDef(ParamStr(3), 0);
  LoopFlag := ParseIntDef(ParamStr(4), 1);

  if not FileExists(FileName) then
  begin
    WriteLn(StdErr, 'File not found: ', FileName);
    Halt(2);
  end;

  // --- 1. Чтение и открытие декодера ---
  try
    Ext := ExtractFileExt(FileName);
    Data := TTuneDecoders.ReadData(FileName);
    Decoder := TTuneDecoders.OpenData(Data, Ext);
  except
    on E: Exception do
    begin
      WriteLn(StdErr, 'Load error: ', E.Message);
      Halt(3);
    end;
  end;

  if Decoder = nil then
  begin
    WriteLn(StdErr, 'Unknown format: ', Ext);
    Halt(4);
  end;

  Info := Decoder.GetInfo;

  if (TrackIdx < 0) or (TrackIdx >= Info.TrackCount) then
    TrackIdx := Info.DefaultTrack;

  WriteLn('File:    ', FileName);
  WriteLn('Format:  ', Ext);
  WriteLn('Title:   ', Info.Title);
  WriteLn('Author:  ', Info.Artist);
  WriteLn('Tracks:  ', Info.TrackCount, ' (playing ', TrackIdx, ')');
  WriteLn('Rate:    ', Info.SampleRate, ' Hz, ', Info.Channels, ' ch');

  // --- 2. Создание плеера ---
  Player := TTunePlayer.Create(Decoder);
  try
    Player.SelectTrack(TrackIdx);
    Player.TrackLoop := LoopFlag <> 0;
    Player.SetVolume(80);
    Player.Play;

    Status := Player.Status;
    WriteLn('Duration: ', FormatTime(Status.DurationSeconds));
    WriteLn('--- playing (Ctrl+C to stop) ---');

    StartTick := GetTickCount64;
    LastPaint := 0;

    // --- 3. Цикл опроса состояния ---
    while True do
    begin
      Status := Player.Status;

      case Status.State of
        TTunePlayerState.Finished, TTunePlayerState.Stopped:
          begin
            WriteLn;
            WriteLn('Finished.');
            Break;
          end;
      end;

      if Status.Error <> '' then
      begin
        WriteLn;
        WriteLn(StdErr, 'Playback error: ', Status.Error);
        ExitCode := 5;
        Break;
      end;

      Elapsed := (GetTickCount64 - StartTick) / 1000.0;
      if (MaxSec > 0) and (Elapsed >= MaxSec) then
      begin
        WriteLn;
        WriteLn('Time limit reached.');
        Break;
      end;

      // Обновляем строку прогресса ~10 раз в секунду
      if GetTickCount64 - LastPaint >= 100 then
      begin
        LastPaint := GetTickCount64;
        if Status.DurationSeconds > 0 then
          Write(#13, FormatTime(Status.Seconds), ' / ',
            FormatTime(Status.DurationSeconds),
            '  [', Trunc(Status.Seconds * 100 / Status.DurationSeconds), '%] ')
        else
          Write(#13, FormatTime(Status.Seconds), '  ');
        Flush(Output);
      end;

      // Обработка Ctrl+C не блокирует поток — TThread продолжает работу,
      // но мы можем корректно завершиться по Terminate.
      Sleep(50);
    end;
  finally
    Player.Free;
  end;

  Halt(ExitCode);
end.

