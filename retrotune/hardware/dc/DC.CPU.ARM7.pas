unit DC.CPU.ARM7;
{$mode objfpc}{$H+}
// ARM7DI (ARMv3) interpreter. Bus accesses use integer addresses, never pointers.

interface

uses
  SysUtils, Core.Snapshots;

type
  TARMRead = function(Address: Cardinal; Size: Integer): Cardinal of object;

  TARMWrite = procedure(Address, Value: Cardinal; Size: Integer) of object;

  TARM7 = class
  private
    FRead: TARMRead;
    FWrite: TARMWrite;
    FBanked: array[0..5, 0..6] of Cardinal;
    FSaved: array[0..5] of Cardinal;
    function Reg(Index: Integer): Cardinal;
    function Condition(Code: Integer): Boolean;
    procedure SetPSR(Value: Cardinal);
    procedure NZ(Value: Cardinal);
    function Operand(Op: Cardinal; var Carry: Cardinal): Cardinal;
    procedure ExceptionEntry(Mode: Integer; Vector: Cardinal);
    // User mode view of R0..R14 from any mode (LDM/STM with the S bit).
    function UserReg(Index: Integer): Cardinal;
    procedure SetUserReg(Index: Integer; Value: Cardinal);
  public
    R: array[0..15] of Cardinal;
    PSR, SPSR: Cardinal;
    constructor Create(Read: TARMRead; Write: TARMWrite);
    procedure Reset;
    function Step(FIQ: Boolean): Integer;
    // Banked registers and saved PSRs; R, PSR and SPSR are public fields.
    procedure SerializeBanks(Archive: TStateArchive);
  end;

function ARMAdd(A, B: Cardinal): Cardinal; inline;

function ARMSub(A, B: Cardinal): Cardinal; inline;

implementation

uses
  HW.ARM;

function ARMAdd(A, B: Cardinal): Cardinal;
begin
  Result := Cardinal((UInt64(A) + B) and $FFFFFFFF);
end;

function ARMSub(A, B: Cardinal): Cardinal;
begin
  Result := Cardinal((UInt64(A) + UInt64($100000000) - B) and $FFFFFFFF);
end;

function Bank(Mode: Integer): Integer; inline;
begin
  case Mode and 31 of
    $11:
      Result := 1;
    $12:
      Result := 2;
    $13:
      Result := 3;
    $17:
      Result := 4;
    $1B:
      Result := 5;
  else
    Result := 0;
  end;
end;

constructor TARM7.Create(Read: TARMRead; Write: TARMWrite);
begin
  inherited Create;
  FRead := Read;
  FWrite := Write;
  Reset;
end;

procedure TARM7.SerializeBanks(Archive: TStateArchive);
begin
  Archive.Field(FBanked, SizeOf(FBanked));
  Archive.Field(FSaved, SizeOf(FSaved));
end;

procedure TARM7.Reset;
begin
  FillChar(R, SizeOf(R), 0);
  FillChar(FBanked, SizeOf(FBanked), 0);
  FillChar(FSaved, SizeOf(FSaved), 0);
  PSR := $D3;
  SPSR := 0;
end;

function TARM7.Reg(Index: Integer): Cardinal;
begin
  Result := R[Index];
  if Index = 15 then
    Result := ARMAdd(Result, 8);
end;

procedure TARM7.SetPSR(Value: Cardinal);
var
  Old, New: Integer;
  Start, i, OldBank, NewBank: Integer;
begin
  Old := Bank(PSR and 31);
  New := Bank(Value and 31);
  if Old <> New then
  begin
    Start := 13;
    if (Old = 1) or (New = 1) then
      Start := 8;
    for i := Start to 14 do
    begin
      OldBank := Old;
      NewBank := New;
      if i < 13 then
      begin
        if Old <> 1 then
          OldBank := 0;
        if New <> 1 then
          NewBank := 0;
      end;
      FBanked[OldBank, i - 8] := R[i];
      R[i] := FBanked[NewBank, i - 8];
    end;
    FSaved[Old] := SPSR;
    SPSR := FSaved[New];
  end;
  PSR := Value;
end;

// R8..R12 are banked in FIQ mode only, R13/R14 in every privileged mode.
function TARM7.UserReg(Index: Integer): Cardinal;
var
  Current: Integer;
begin
  Current := Bank(PSR and 31);
  if (Current <> 0) and ((Index >= 13) or ((Index >= 8) and (Current = 1))) then
    Result := FBanked[0, Index - 8]
  else
    Result := R[Index];
end;

procedure TARM7.SetUserReg(Index: Integer; Value: Cardinal);
var
  Current: Integer;
begin
  Current := Bank(PSR and 31);
  if (Current <> 0) and ((Index >= 13) or ((Index >= 8) and (Current = 1))) then
    FBanked[0, Index - 8] := Value
  else
    R[Index] := Value;
end;

procedure TARM7.NZ(Value: Cardinal);
begin
  PSR := (PSR and $3FFFFFFF) or (Value and $80000000);
  if Value = 0 then
    PSR := PSR or $40000000;
end;

function TARM7.Condition(Code: Integer): Boolean;
var
  N, Z, C, V: Boolean;
begin
  N := PSR and $80000000 <> 0;
  Z := PSR and $40000000 <> 0;
  C := PSR and $20000000 <> 0;
  V := PSR and $10000000 <> 0;
  case Code shr 1 of
    0:
      Result := Z;
    1:
      Result := C;
    2:
      Result := N;
    3:
      Result := V;
    4:
      Result := C and not Z;
    5:
      Result := N = V;
    6:
      Result := (N = V) and not Z;
  else
    Result := True;
  end;
  if Code and 1 <> 0 then
    Result := not Result;
end;

function TARM7.Operand(Op: Cardinal; var Carry: Cardinal): Cardinal;
var
  Count: Integer;
  Value: Cardinal;
  Immediate: Boolean;
begin
  if Op and $02000000 <> 0 then
  begin
    Count := Integer((Op shr 8) and 15) * 2;
    Result := ARMRotateRight(Op and 255, Count);
    if Count <> 0 then
      Carry := Result shr 31;
    Exit;
  end;
  Value := Reg(Op and 15);
  Count := Integer((Op shr 7) and 31);
  Immediate := Op and $10 = 0;
  if not Immediate then
  begin
    Count := Reg((Op shr 8) and 15) and 255;
    if Op and 15 = 15 then
      Value := ARMAdd(Value, 4);
  end;
  Result := ARMShift(Value, (Op shr 5) and 3, Count, Immediate, Carry);
end;

procedure TARM7.ExceptionEntry(Mode: Integer; Vector: Cardinal);
var
  Old, ReturnAddress: Cardinal;
begin
  Old := PSR;
  ReturnAddress := ARMAdd(R[15], 4);
  SetPSR((PSR and $FFFFFFC0) or Cardinal(Mode) or $80);
  SPSR := Old;
  R[14] := ReturnAddress;
  R[15] := Vector;
  if Mode = $11 then
    PSR := PSR or $40;
end;

function TARM7.Step(FIQ: Boolean): Integer;
var
  PC, Op, Next: Cardinal;
  RD, RN: Integer;
  Load: Boolean;
  Carry: Cardinal;
  List, Count, i: Cardinal;
  Base, Address, Writeback, Adjusted, Offset, Value, V, V1, V2, Mask: Cardinal;
  Up, Before, UserBank, DoWriteBack, Arithmetic, SetFlags: Boolean;
  SizeInt: Integer;
  Kind, RM, RS, Dest: Cardinal;
  Old: Cardinal;
  M, S, SignedProduct: Int64;
  V64, Prior, Lo, Hi: UInt64;
  Sum: UInt64;
  Overflow: Boolean;
  AA, BB: Cardinal;
begin
  Result := 2;
  if FIQ and (PSR and $40 = 0) then
  begin
    ExceptionEntry($11, $1C);
    Exit(4);
  end;

  PC := R[15];
  Op := FRead(PC, 4);
  if not Condition(Op shr 28) then
  begin
    R[15] := ARMAdd(PC, 4);
    Exit;
  end;

  Next := ARMAdd(PC, 4);
  RD := Integer((Op shr 12) and 15);
  RN := Integer((Op shr 16) and 15);
  Load := Op and $00100000 <> 0;
  Carry := (PSR shr 29) and 1;
  if Op and $0F000000 = $0F000000 then
  begin
    ExceptionEntry($13, 8);
    Exit(4);
  end;

  if Op and $0FFFFFF0 = $012FFF10 then
  begin
    Next := Reg(Op and 15) and $FFFFFFFC;
    R[15] := Next;
    Exit(4);
  end;

  if Op and $0E000000 = $0A000000 then
  begin
    if Op and $01000000 <> 0 then
      R[14] := Next;
    Offset := Cardinal(Int64(Op and $FFFFFF) * 4);
    if Op and $800000 <> 0 then
      Offset := Cardinal(Int64(Op and $FFFFFF) * 4 - $4000000);
    Next := Cardinal((Int64(PC) + 8 + Int64(Int64(Op and $FFFFFF) * 4)
      - Ord(Op and $800000 <> 0) * $4000000 + $100000000) and $FFFFFFFF);
    Result := 4;
  end
  else if Op and $0E000000 = $08000000 then
  begin
    List := Op and $FFFF;
    Count := 0;
    for i := 0 to 15 do
      if List and (1 shl i) <> 0 then
        Inc(Count);
    if Count = 0 then
      raise EArgumentException.Create('ARM empty register list');

    Base := Reg(RN);
    Address := Base;
    Up := Op and $00800000 <> 0;
    Before := Op and $01000000 <> 0;
    if Up then
    begin
      if Before then
        Address := ARMAdd(Base, 4);
    end
    else
    begin
      Address := ARMSub(Base, Count * 4);
      if not Before then
        Address := ARMAdd(Address, 4);
    end;
    if Up then
      Writeback := ARMAdd(Base, Count * 4)
    else
      Writeback := ARMSub(Base, Count * 4);
    // S bit: STM, and LDM without R15, transfer the user mode registers.
    UserBank := (Op and $00400000 <> 0) and not (Load and (List and $8000 <> 0));

    for i := 0 to 15 do
      if List and (1 shl i) <> 0 then
      begin
        if Load then
        begin
          V := FRead(Address, 4);
          if i = 15 then
            Next := V and $FFFFFFFC
          else if UserBank then
            SetUserReg(i, V)
          else
            R[i] := V;
        end
        else
        begin
          if UserBank and (i < 15) then
            V := UserReg(i)
          else
            V := Reg(i);
          if i = 15 then
            V := ARMAdd(V, 4);
          FWrite(Address, V, 4);
        end;
        Address := ARMAdd(Address, 4);
      end;
    if (Op and $00200000 <> 0) and not (Load and (List and (1 shl RN) <> 0)) then
      R[RN] := Writeback;
    if Load and (List and $8000 <> 0) and (Op and $00400000 <> 0) then
      SetPSR(SPSR);
    Result := 2 + Count;
  end
  else if Op and $0C000000 = $04000000 then
  begin
    Offset := Op and $FFF;
    if Op and $02000000 <> 0 then
      Offset := ARMShift(Reg(Op and 15), (Op shr 5) and 3, (Op shr 7) and 31, True, Carry);
    Base := Reg(RN);
    if Op and $00800000 <> 0 then
      Adjusted := ARMAdd(Base, Offset)
    else
      Adjusted := ARMSub(Base, Offset);
    Address := Adjusted;
    if Op and $01000000 = 0 then
      Address := Base;
    SizeInt := 4;
    if Op and $00400000 <> 0 then
      SizeInt := 1;
    DoWriteBack := (Op and $00200000 <> 0) or (Op and $01000000 = 0);
    if Load then
    begin
      Value := FRead(Address, SizeInt);
      // With the base as destination the loaded value wins over writeback.
      if DoWriteBack then
        R[RN] := Adjusted;
      if RD = 15 then
        Next := Value and $FFFFFFFC
      else
        R[RD] := Value;
    end
    else
    begin
      Value := Reg(RD);
      if RD = 15 then
        Value := ARMAdd(Value, 4);
      FWrite(Address, Value, SizeInt);
      if DoWriteBack then
        R[RN] := Adjusted;
    end;
    Result := 3;
  end
  else if Op and $0FBF0FFF = $010F0000 then
  begin
    V := PSR;
    if Op and $00400000 <> 0 then
      V := SPSR;
    R[RD] := V;
  end
  else if Op and $0DB0F000 = $0120F000 then
  begin
    V := Operand(Op, Carry);
    Mask := 0;
    for i := 0 to 3 do
      if Op and (1 shl (16 + i)) <> 0 then
        Mask := Mask or ($FF shl (i * 8));
    if Op and $00400000 <> 0 then
      SPSR := (SPSR and not Mask) or (V and Mask)
    else
    begin
      if Bank(PSR and 31) = 0 then
        Mask := Mask and $FF000000;
      SetPSR((PSR and not Mask) or (V and Mask));
    end;
  end
  else if Op and $0FC000F0 = $00000090 then
  begin
    RM := Op and 15;
    RS := (Op shr 8) and 15;
    Dest := (Op shr 16) and 15;
    V64 := UInt64(Reg(RM)) * Reg(RS);
    if Op and $00200000 <> 0 then
      V64 := V64 + Reg(RD);
    R[Dest] := Cardinal(V64 and $FFFFFFFF);
    if Load then
      NZ(R[Dest]);
    Result := 4;
  end
  else if Op and $0F8000F0 = $00800090 then
  begin
    RM := Reg(Op and 15);
    RS := Reg((Op shr 8) and 15);
    if Op and $00400000 <> 0 then
    begin
      M := Int64(RM);
      if RM and $80000000 <> 0 then
        Dec(M, $100000000);
      S := Int64(RS);
      if RS and $80000000 <> 0 then
        Dec(S, $100000000);
      SignedProduct := M * S;
      if SignedProduct < 0 then
        V64 := (not UInt64(-SignedProduct)) + 1
      else
        V64 := UInt64(SignedProduct);
    end
    else
      V64 := UInt64(RM) * RS;
    if Op and $00200000 <> 0 then
    begin
      Prior := UInt64(R[RN]) shl 32 or R[RD];
      Lo := UInt64(Cardinal(V64 and $FFFFFFFF)) + Cardinal(Prior and $FFFFFFFF);
      Hi := (V64 shr 32) + (Prior shr 32) + (Lo shr 32);
      V64 := ((Hi and $FFFFFFFF) shl 32) or (Lo and $FFFFFFFF);
    end;
    R[RD] := Cardinal(V64 and $FFFFFFFF);
    R[RN] := Cardinal(V64 shr 32);
    if Load then
    begin
      PSR := (PSR and $3FFFFFFF) or (R[RN] and $80000000);
      if V64 = 0 then
        PSR := PSR or $40000000;
    end;
    Result := 5;
  end
  else if Op and $0FB00FF0 = $01000090 then
  begin
    SizeInt := 4;
    if Op and $00400000 <> 0 then
      SizeInt := 1;
    Address := Reg(RN);
    Old := FRead(Address, SizeInt);
    FWrite(Address, Reg(Op and 15), SizeInt);
    R[RD] := Old;
    Result := 4;
  end
  else if (Op and $0E000090 = $00000090) and (Op and $60 <> 0) then
  begin
    if Op and $00400000 <> 0 then
      Offset := ((Op shr 4) and $F0) or (Op and 15)
    else
      Offset := Reg(Op and 15);
    Base := Reg(RN);
    if Op and $00800000 <> 0 then
      Adjusted := ARMAdd(Base, Offset)
    else
      Adjusted := ARMSub(Base, Offset);
    Address := Adjusted;
    if Op and $01000000 = 0 then
      Address := Base;
    Kind := (Op shr 5) and 3;
    if Load then
    begin
      SizeInt := 2;
      if Kind = 2 then
        SizeInt := 1;
      V := FRead(Address, SizeInt);
      if Kind = 2 then
      begin
        if V and $80 <> 0 then
          V := V or $FFFFFF00;
      end
      else if Kind = 3 then
        if V and $8000 <> 0 then
          V := V or $FFFF0000;
      R[RD] := V;
    end
    else
      FWrite(Address, Reg(RD), 2);
    if (Op and $00200000 <> 0) or (Op and $01000000 = 0) then
      R[RN] := Adjusted;
    Result := 3;
  end
  else if Op and $0C000000 = 0 then
  begin
    Kind := (Op shr 21) and 15;
    V1 := Reg(RN);
    V2 := Operand(Op, Carry);
    V := 0;
    Arithmetic := (((Kind >= 2) and (Kind <= 7)) or (Kind = 10) or (Kind = 11));
    Sum := 0;
    case Kind of
      0, 8: V := V1 and V2;
      1, 9: V := V1 xor V2;
      2, 10: Sum := UInt64(V1) + (V2 xor $FFFFFFFF) + 1;
      3: Sum := UInt64(V2) + (V1 xor $FFFFFFFF) + 1;
      4, 11: Sum := UInt64(V1) + V2;
      5: Sum := UInt64(V1) + V2 + ((PSR shr 29) and 1);
      6: Sum := UInt64(V1) + (V2 xor $FFFFFFFF) + ((PSR shr 29) and 1);
      7: Sum := UInt64(V2) + (V1 xor $FFFFFFFF) + ((PSR shr 29) and 1);
      12: V := V1 or V2;
      13: V := V2;
      14: V := V1 and not V2;
      15: V := not V2;
    end;
    if Arithmetic then
      V := Cardinal(Sum and $FFFFFFFF);
    SetFlags := Load or (((Kind >= 8) and (Kind <= 11)));
    if SetFlags then
    begin
      NZ(V);
      if Arithmetic then
      begin
        BB := V2;
        AA := V1;
        if ((Kind = 3) or (Kind = 7)) then
        begin
          AA := V2;
          BB := V1;
        end;
        if ((Kind = 2) or (Kind = 3) or (Kind = 6) or (Kind = 7) or (Kind = 10)) then
          Overflow := (AA xor BB) and (AA xor V) and $80000000 <> 0
        else
          Overflow := (not (AA xor BB)) and (AA xor V) and $80000000 <> 0;
        PSR := (PSR and $CFFFFFFF) or (Cardinal(Ord(Sum > $FFFFFFFF)) shl 29) or
          (Cardinal(Ord(Overflow)) shl 28);
      end
      else
        PSR := (PSR and $DFFFFFFF) or (Carry shl 29);
    end;
    if not (((Kind >= 8) and (Kind <= 11))) then
      if RD = 15 then
      begin
        Next := V and $FFFFFFFC;
        if SetFlags then
          SetPSR(SPSR);
        Result := 4;
      end
      else
        R[RD] := V;
  end
  else
    raise EArgumentException.CreateFmt('Unsupported ARM instruction %.8x at %.8x', [Op, PC]);

  R[15] := Next;
end;

end.
