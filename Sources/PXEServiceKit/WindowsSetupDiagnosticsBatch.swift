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
        #"  call :pxease_emit_setup_diagnostics"#,
        #"  pause"#,
        #")"#,
        #"exit /b %PXE_SETUP_EXIT_CODE%"#,
        #":pxease_emit_setup_diagnostics"#,
        #"> COM1 echo PXEase Windows Setup exit code: %PXE_SETUP_EXIT_CODE% 2>nul"#,
        #"if exist "%PXE_COPY_LOGS%" dir /s /b "%PXE_COPY_LOGS%""#,
        #"if exist "%PXE_COPY_LOGS%" dir /s /b "%PXE_COPY_LOGS%" > COM1 2>nul"#,
        #"for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do call :pxease_emit_setup_log "%%D:\$WINDOWS.~BT\Sources\Panther\setuperr.log""#,
        #"for %%D in (C D E F G H I J K L M N O P Q R S T U V W X Y Z) do call :pxease_emit_setup_log "%%D:\Windows\Panther\setuperr.log""#,
        #"exit /b 0"#,
        #":pxease_emit_setup_log"#,
        #"if not exist "%~1" exit /b 0"#,
        #"echo ===== PXEase Setup error log: %~1 ====="#,
        #"type "%~1""#,
        #"> COM1 echo ===== PXEase Setup error log: %~1 ===== 2>nul"#,
        #"type "%~1" > COM1 2>nul"#,
        #"> COM1 echo ===== PXEase end Setup error log ===== 2>nul"#,
        #"exit /b 0"#,
        "",
    ]
}
