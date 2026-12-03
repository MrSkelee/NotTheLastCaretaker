@echo off
rem Builds NotTheLastCaretaker.exe with the C# compiler that comes with Windows (.NET Framework 4.x). No installs needed.
setlocal
set F=%WINDIR%\Microsoft.NET\Framework64\v4.0.30319
set W=%F%\WPF
cd /d "%~dp0"
"%F%\csc.exe" -nologo -target:winexe -optimize+ -win32icon:icon.ico -out:NotTheLastCaretaker.exe ^
  -r:"%W%\PresentationFramework.dll" -r:"%W%\PresentationCore.dll" -r:"%W%\WindowsBase.dll" -r:"%F%\System.Xaml.dll" ^
  -r:"%F%\System.IO.Compression.dll" -r:"%F%\System.IO.Compression.FileSystem.dll" -r:System.dll -r:System.Core.dll ^
  Launcher.cs Ui.cs
