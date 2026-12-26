import Foundation

/// Shared, credential-free Windows Setup failure diagnostics for both local
/// and protected-SMB WinPE launchers. Setup's GUI must return before these
/// lines execute, so the exit code is frozen before `pause` or log inspection
/// can overwrite ERRORLEVEL. COM1 is best-effort evidence for QEMU and iLO;
/// the same information remains visible in the attended WinPE console.
enum WindowsSetupDiagnosticsBatch {
    static let copyLogsArgument = #"/copylogs %PXE_COPY_LOGS%"#

    static let preparationLines = [
        #"set "PXE_COPY_LOGS=X:\PXEaseSetupLogs""#,
        #"set "PXE_SETUP_EXIT_CODE=0""#,
    ]

    static let completionLines = [
        #"set "PXE_SETUP_EXIT_CODE=%errorlevel%""#,
        #"if not "%PXE_SETUP_EXIT_CODE%"=="0" ("#,
        #"  echo Windows Setup exited with error %PXE_SETUP_EXIT_CODE%."#,
        #"  > X:\PXEaseSetupExitCode.txt echo %PXE_SETUP_EXIT_CODE%"#,
        #"  call :pxease_retain_setup_diagnostics"#,
        #"  call :pxease_emit_setup_diagnostics"#,
        #"  pause"#,
        #")"#,
        #"exit /b %PXE_SETUP_EXIT_CODE%"#,
        #":pxease_retain_setup_diagnostics"#,
        #"for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y) do if exist "%%D:\$WINDOWS.~BT" call :pxease_retain_setup_diagnostics_on "%%D:""#,
        #"exit /b 0"#,
        #":pxease_retain_setup_diagnostics_on"#,
        #"set "PXE_DIAGNOSTIC_DESTINATION=%~1\PXEaseSetupLogs""#,
        #"if not exist "%PXE_DIAGNOSTIC_DESTINATION%" md "%PXE_DIAGNOSTIC_DESTINATION%" 2>nul"#,
        #"> "%PXE_DIAGNOSTIC_DESTINATION%\PXEaseSetupExitCode.txt" echo %PXE_SETUP_EXIT_CODE%"#,
        #"if exist "%PXE_COPY_LOGS%\NUL" xcopy "%PXE_COPY_LOGS%" "%PXE_DIAGNOSTIC_DESTINATION%\CopyLogs\" /e /i /h /y >nul 2>&1"#,
        #"if exist "%PXE_COPY_LOGS%" if not exist "%PXE_COPY_LOGS%\NUL" copy /y "%PXE_COPY_LOGS%" "%PXE_DIAGNOSTIC_DESTINATION%\CopyLogs.bin" >nul 2>&1"#,
        #"for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do if exist "%%D:\$WINDOWS.~BT\Sources\Panther\setuperr.log" copy /y "%%D:\$WINDOWS.~BT\Sources\Panther\setuperr.log" "%PXE_DIAGNOSTIC_DESTINATION%\%%D-WindowsBT-setuperr.log" >nul 2>&1"#,
        #"for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do if exist "%%D:\$WINDOWS.~BT\Sources\Panther\setupact.log" copy /y "%%D:\$WINDOWS.~BT\Sources\Panther\setupact.log" "%PXE_DIAGNOSTIC_DESTINATION%\%%D-WindowsBT-setupact.log" >nul 2>&1"#,
        #"for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do if exist "%%D:\Windows\Panther\setuperr.log" copy /y "%%D:\Windows\Panther\setuperr.log" "%PXE_DIAGNOSTIC_DESTINATION%\%%D-Windows-setuperr.log" >nul 2>&1"#,
        #"for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do if exist "%%D:\Windows\Panther\setupact.log" copy /y "%%D:\Windows\Panther\setupact.log" "%PXE_DIAGNOSTIC_DESTINATION%\%%D-Windows-setupact.log" >nul 2>&1"#,
        #"exit /b 0"#,
        #":pxease_emit_setup_diagnostics"#,
        #"mode COM1: BAUD=115200 PARITY=n DATA=8 STOP=1 >nul 2>&1"#,
        #"> \\.\COM1 echo IPXease Windows Setup exit code: %PXE_SETUP_EXIT_CODE% 2>nul"#,
        #"if exist "%PXE_COPY_LOGS%" dir /s /b "%PXE_COPY_LOGS%""#,
        #"if exist "%PXE_COPY_LOGS%" dir /s /b "%PXE_COPY_LOGS%" > \\.\COM1 2>nul"#,
        #"for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do call :pxease_emit_setup_log "%%D:\$WINDOWS.~BT\Sources\Panther\setuperr.log""#,
        #"for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do call :pxease_emit_setup_log "%%D:\Windows\Panther\setuperr.log""#,
        #"exit /b 0"#,
        #":pxease_emit_setup_log"#,
        #"if not exist "%~1" exit /b 0"#,
        #"echo ===== IPXease Setup error log: %~1 ====="#,
        #"type "%~1""#,
        #"> \\.\COM1 echo ===== IPXease Setup error log: %~1 ===== 2>nul"#,
        #"type "%~1" > \\.\COM1 2>nul"#,
        #"> \\.\COM1 echo ===== IPXease end Setup error log ===== 2>nul"#,
        #"exit /b 0"#,
        "",
    ]
}
