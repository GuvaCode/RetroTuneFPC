unit A2600.CPU;
{$mode Delphi}{$H+}
interface

uses
  C64.CPU, Core.Snapshots;

type
  // The 6507 shares the NMOS instruction/bus engine and decimal arithmetic.
  // Its 13-bit address decoding and unconnected interrupt pins belong to the bus.
  TCPU6507 = class(TCPU6510)
  public
    procedure SerializeState(State: TStateArchive); reintroduce;
  end;

implementation

uses
  Classes, NES.State;

procedure TCPU6507.SerializeState(State: TStateArchive);
var Memory: TMemoryStream;
    Archive: TNesStateArchive;
begin
  // Retain the existing CPU snapshot representation without exposing NES
  // archive details to the console or to clients of the Atari core.
  Memory := TMemoryStream.Create;
  try
    Archive := TNesStateArchive.Create(Memory, False, 10);
    try
      inherited SerializeState(Archive);
    finally
      Archive.Free;
    end;
    State.Field(Memory.Memory^, Memory.Size);
    if State.Loading then
    begin
      Memory.Position := 0;
      Archive := TNesStateArchive.Create(Memory, True, 10);
      try
        inherited SerializeState(Archive);
      finally
        Archive.Free;
      end;
    end;
  finally
    Memory.Free;
  end;
end;

end.

