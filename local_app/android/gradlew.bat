@echo off
where gradle >nul 2>nul
if errorlevel 1 (
  echo Gradle 9.3.1 is required. CI installs it with gradle/actions/setup-gradle.
  exit /b 1
)
gradle %*
