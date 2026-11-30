unit FPC.Compat;
{$mode delphi}{$H+}
interface
type TAlphaColor = Cardinal;
{$IF FPC_FULLVERSION < 30200}
type TArray<T> = array of T;
{$ENDIF}
const
  vkBack=8; vkTab=9; vkReturn=13; vkShift=16; vkControl=17; vkCapital=20;
  vkSpace=32; vkHome=36; vkEnd=35; vkLeft=37; vkUp=38; vkRight=39; vkDown=40;
  vkInsert=45; vkDelete=46; vkLMenu=164; vkRMenu=165;
  vk0=48; vk1=49; vk2=50; vk3=51; vk4=52; vk5=53; vk6=54; vk7=55; vk8=56; vk9=57;
  vkA=65; vkB=66; vkC=67; vkD=68; vkE=69; vkF=70; vkG=71; vkH=72; vkI=73;
  vkJ=74; vkK=75; vkL=76; vkM=77; vkN=78; vkO=79; vkP=80; vkQ=81; vkR=82;
  vkS=83; vkT=84; vkU=85; vkV=86; vkW=87; vkX=88; vkY=89; vkZ=90;
function FPCDouble(Value: Double): Double; inline;
function FPCSingle(Value: Single): Single; inline;
implementation
function FPCSingle(Value: Single): Single;
begin Result:=Value; end;
function FPCDouble(Value: Double): Double;
begin Result:=Value; end;
end.
