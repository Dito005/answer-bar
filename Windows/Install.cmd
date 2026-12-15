@echo off
setlocal
set "target=%LOCALAPPDATA%\AnswerBar"
if not exist "%target%" mkdir "%target%"
copy /Y "%~dp0AnswerBar.exe" "%target%\AnswerBar.exe" >nul
if errorlevel 1 (
  echo Quit Answer Bar from the notification area and try again.
  pause
  exit /b 1
)
powershell.exe -NoProfile -Command "$s=New-Object -ComObject WScript.Shell; $link=$s.CreateShortcut([IO.Path]::Combine([Environment]::GetFolderPath('Programs'),'Answer Bar.lnk')); $link.TargetPath=$env:target+'\AnswerBar.exe'; $link.WorkingDirectory=$env:target; $link.Save()"
start "" "%target%\AnswerBar.exe"
