{ This file was automatically created by Lazarus. Do not edit!
  This source is only used to compile and install the package.
 }

unit ZxTunePackage;

{$warn 5023 off : no warning about unused units}
interface

uses
  ZXTuneList, Slider, ZXSpectrumView, BGRATabBar, ZXTunePlaylists, 
  BGRAPlayerToolbar, RetroTune.Spectrum, LazarusPackageIntf;

implementation

procedure Register;
begin
  RegisterUnit('ZXTuneList', @ZXTuneList.Register);
  RegisterUnit('Slider', @Slider.Register);
  RegisterUnit('ZXSpectrumView', @ZXSpectrumView.Register);
  RegisterUnit('BGRATabBar', @BGRATabBar.Register);
  RegisterUnit('BGRAPlayerToolbar', @BGRAPlayerToolbar.Register);
end;

initialization
  RegisterPackage('ZxTunePackage', @Register);
end.
