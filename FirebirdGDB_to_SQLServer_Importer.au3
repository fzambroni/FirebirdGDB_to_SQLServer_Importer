#NoTrayIcon
#Region ;**** Directives created by AutoIt3Wrapper_GUI ****
#AutoIt3Wrapper_Icon=database.ico
#AutoIt3Wrapper_UseUpx=n
#AutoIt3Wrapper_UseX64=y
#AutoIt3Wrapper_Res_Description=Firebird GDB to SQLServer Importer
#AutoIt3Wrapper_Res_Fileversion=2.0.0.0
#AutoIt3Wrapper_Res_ProductName=Firebird GDB to SQLServer Importer
#AutoIt3Wrapper_Res_ProductVersion=2.0.0.0
#AutoIt3Wrapper_Res_CompanyName=Fabricio Zambroni
#AutoIt3Wrapper_Res_LegalCopyright=Copyright © 2026 Fabricio Zambroni
#AutoIt3Wrapper_Res_File_Add=E:\GitHub\FirebirdGDB_to_SQLServer_Importer\Updater.exe
#AutoIt3Wrapper_Res_File_Add=E:\GitHub\FirebirdGDB_to_SQLServer_Importer\Help.html
#AutoIt3Wrapper_Res_File_Add=E:\GitHub\FirebirdGDB_to_SQLServer_Importer\splash.jpg
#AutoIt3Wrapper_Run_After=E:\GitHub\FirebirdGDB_to_SQLServer_Importer\FileUpdate.exe
#EndRegion ;**** Directives created by AutoIt3Wrapper_GUI ****

#cs ----------------------------------------------------------------------------
    Firebird GDB -> SQL Server Importer  (v2)
    ------------------------------------------------
    English-only UI

    What is new in v2
      - Multi-row INSERT batches (hundreds of rows per round trip) instead of one INSERT per row.
      - Firebird rows are fetched in blocks (GetRows) and literals are built from cached metadata.
      - No GUI reads inside the row loop, buffered log file, time-throttled UI refresh.
      - Duplicate pre-checks only run when really needed (append mode after a failed batch).
      - PL_0439 scan limited to the imported tables / text columns that can hold the bad value.
      - Clean redesigned window: table filter, row counts, live per-table status, speed/ETA,
        drag & drop of the .gdb file, connection LEDs, database picker.
      - Pre-flight check, optional backup before clear, optional FK validation after load,
        per-table CSV summary, result window, sleep prevention while running.
      - Ortems safety rules are preserved: semantic order + FK topological order, parent
        auto-selection, orphan WO chains, B_DT / B_STOC rules, E_OF_VER effectivity dates,
        PL_0439 export date-format repair.
#ce ----------------------------------------------------------------------------

#include <GUIConstantsEx.au3>
#include <WindowsConstants.au3>
#include <ScrollBarConstants.au3>
#include <EditConstants.au3>
#include <GuiEdit.au3>
#include <StaticConstants.au3>
#include <ButtonConstants.au3>
#include <ComboConstants.au3>
#include <ProgressConstants.au3>
#include <ListViewConstants.au3>
#include <GuiListView.au3>
#include <GuiComboBox.au3>
#include <WindowsStylesConstants.au3>
#include <InetConstants.au3>
#include "Updater_lib2.au3"

Opt("MustDeclareVars", 1)
Opt("GUICloseOnESC", 0)

Global $GitHubAppName = "FirebirdGDB_to_SQLServer_Importer"
Global $g_sIniPath = @ScriptDir & "\Settings.ini"

; ---------------------------------------------------------------------------
; Splash screen
; ---------------------------------------------------------------------------
Global $splashWin_X = 640
Global $splashWin_Y = 360
Global $WinPos_X = -1
Global $WinPos_Y = -1
Global $Label_Percentage = "30%"
Global $Progress_Splash = "0"
Global $hGUI ;Handle of main screen - Must be declared
Global $sSplashPath = @ScriptDir & "\splash.jpg"
FileInstall("splash.jpg", $sSplashPath, 1)
_splash("on")
GUICtrlSetData($Label_Percentage, "30%")
GUICtrlSetData($Progress_Splash, 30)

; Skip automatic update checks when running the .au3 directly (dev mode) or when AutoCheck=0.
If Not StringInStr(StringLower(@ScriptName), ".au3") And IniRead($g_sIniPath, "Update", "AutoCheck", "1") = "1" Then
	_CheckGitHubUpdate()
EndIf

; ---------------------------------------------------------------------------
; Globals
; ---------------------------------------------------------------------------
Global $g_oFbConn = 0
Global $g_oSqlConn = 0
Global $g_sSqlDriverUsed = ""
Global $g_sLogFile = ""
Global $g_hLog = -1
Global $g_sLastExportDir = ""
Global $g_sLastCsv = ""

Global $g_iInsertRows = 500
Global $g_bVerboseMode = False
Global $g_iVerboseSqlMaxChars = 3000

Global $g_bAbort = False
Global $g_bRunning = False
Global $g_sCurrentSql = ""
Global $g_iErrorCount = 0
Global $g_iMaxErrors = 50
Global $g_iWarningCount = 0
Global $g_iSkippedDuplicates = 0
Global $g_iSkippedRows = 0
Global $g_iSkippedTables = 0
Global $g_iInsertedRows = 0
Global $g_iQuarantinedRows = 0

; Ortems safety
Global $g_bOrtemsSafe = True
Global $g_sStockTokens = "FORGED RING|PACKAGING"
Global $g_aOrphanWOs[0]
Global $g_aOrphanWOs2[0]
Global $g_iOrphanRowsSkipped = 0
Global $g_iEffFixups = 0
Global $g_iDateFmtFixups = 0
Global $g_sDefaultExportDateFormat = "0"
Global $g_dWoStartCache = 0
Global $g_dOrph1 = 0
Global $g_dOrph2 = 0

; Cached run options (never read the GUI inside row loops)
Global $g_bEmptyAsNull = True
Global $g_bFallbackNotNull = True
Global $g_bSkipDup = True
Global $g_bClearMode = False

; Caches
Global $g_dFbTables = 0
Global $g_dTgtTables = 0
Global $g_dFbColCache = 0

; COM error state
Global $g_bInSqlExec = False
Global $g_bComError = False
Global $g_sLastComError = ""
Global $g_sLastAdoErrorText = ""
Global $g_sLastNative = ""
Global $g_bLastSqlExecFailed = False
Global $g_bQuietCom = False
Global $g_oComErr = ObjEvent("AutoIt.Error", "_ComErrHandler")

; Current table counters (used by the insert engine)
Global $g_tRead = 0
Global $g_tIns = 0
Global $g_tDup = 0
Global $g_tSkip = 0
Global $g_tQuar = 0
Global $g_tOrph = 0

; Progress / stats
Global $g_aStat[0][9] ; 0 name,1 srcRows,2 read,3 inserted,4 dup,5 skipped,6 quarantined,7 ms,8 status
Global $g_iRowsDoneTotal = 0
Global $g_iRowsPlanned = 0
Global $g_hRunTimer = 0
Global $g_hUiTimer = 0
Global $g_iLastPct = -1
Global $g_sProgText = ""

; Table list (master data; the ListView only shows the filtered subset)
Global $g_aTbl[0]
Global $g_aTblRows[0]
Global $g_aTblChk[0]
Global $g_aTblStat[0]
Global $g_dTblIdx = ObjCreate("Scripting.Dictionary")
Global $g_dVisIdx = ObjCreate("Scripting.Dictionary")
Global $g_sLastFilter = ""
Global $g_dBtnColor = ObjCreate("Scripting.Dictionary")

; ---------------------------------------------------------------------------
; GUI
; ---------------------------------------------------------------------------
Global $hGUI = GUICreate("Firebird GDB -> SQL Server Importer", 1120, 785, -1, -1, BitOR($WS_CAPTION, $WS_SYSMENU, $WS_MINIMIZEBOX), $WS_EX_ACCEPTFILES)
GUISetFont(9, 400, 0, "Segoe UI")
GUISetBkColor(0xFFFFFF)
GUICtrlSetData($Label_Percentage, "60%")
GUICtrlSetData($Progress_Splash, 60)

; Header
Local $idHdr = GUICtrlCreateLabel("", 0, 0, 1120, 60)
GUICtrlSetBkColor($idHdr, 0x1F2933)
Local $idHdrLine = GUICtrlCreateLabel("", 0, 60, 1120, 3)
GUICtrlSetBkColor($idHdrLine, 0xFF7A18)
Local $idTitle = GUICtrlCreateLabel("Firebird GDB  >>  SQL Server Importer", 20, 9, 700, 28)
GUICtrlSetFont($idTitle, 16, 700, 0, "Segoe UI")
GUICtrlSetColor($idTitle, 0xFFFFFF)
GUICtrlSetBkColor($idTitle, $GUI_BKCOLOR_TRANSPARENT)
Local $idSub = GUICtrlCreateLabel("Fast and safe data migration for Ortems databases", 22, 38, 600, 16)
GUICtrlSetColor($idSub, 0x9AA5B1)
GUICtrlSetBkColor($idSub, $GUI_BKCOLOR_TRANSPARENT)
Local $idVer = GUICtrlCreateLabel("Version " & FileGetVersion(@ScriptFullPath) & "  |  Fabricio Zambroni", 760, 22, 290, 16, $SS_RIGHT)
GUICtrlSetColor($idVer, 0x9AA5B1)
GUICtrlSetBkColor($idVer, $GUI_BKCOLOR_TRANSPARENT)
Global $btnHelp = GUICtrlCreateButton("?", 1058, 12, 44, 36)
Global $idHelpKey = GUICtrlCreateDummy()
Global $g_bHelpDown = False
Local $aAccel[1][2] = [["{F1}", $idHelpKey]]
GUISetAccelerators($aAccel, $hGUI)
GUICtrlSetFont($btnHelp, 13, 700, 0, "Segoe UI")
GUICtrlSetTip($btnHelp, "Open the help")

; ---- Left column: Source ----
_Section("1  |  SOURCE  -  Firebird", 20, 76, 360)
_Lbl("GDB file", 20, 108, 55)
Global $inpGdb = GUICtrlCreateInput("", 80, 104, 225, 23)
GUICtrlSetState($inpGdb, $GUI_DROPACCEPTED)
GUICtrlSetTip($inpGdb, "Type a path, click Browse, or drop a .gdb file on this window.")
Global $btnBrowse = _Btn("Browse...", 310, 104, 70, 23, 0x5C6670)
_Lbl("Server", 20, 140, 55)
Global $inpFbServer = GUICtrlCreateInput("localhost", 80, 136, 110, 23)
_Lbl("Port", 198, 140, 30)
Global $inpFbPort = GUICtrlCreateInput("3050", 230, 136, 50, 23)
_Lbl("User", 290, 140, 30)
Global $inpFbUser = GUICtrlCreateInput("SYSDBA", 322, 136, 58, 23)
_Lbl("Password", 20, 170, 55)
Global $inpFbPass = GUICtrlCreateInput("masterkey", 80, 166, 150, 23, $ES_PASSWORD)
Global $btnTestFb = _Btn("Test connection", 240, 166, 112, 23, 0x2067B2)
Global $ledFb = GUICtrlCreateLabel("", 362, 171, 12, 12)
_Led($ledFb, 0)

; ---- Left column: Target ----
_Section("2  |  TARGET  -  SQL Server", 20, 206, 360)
_Lbl("Server", 20, 238, 55)
Global $inpSqlServer = GUICtrlCreateInput("", 80, 234, 300, 23)
_Lbl("Database", 20, 268, 55)
Global $cmbDb = GUICtrlCreateCombo("", 80, 264, 300, 23)
GUICtrlSetTip($cmbDb, "Type the name or click Test connection to list the databases of the server.")
_Lbl("Login", 20, 298, 55)
Global $cmbAuth = GUICtrlCreateCombo("Windows Authentication", 80, 294, 300, 23, $CBS_DROPDOWNLIST)
GUICtrlSetData($cmbAuth, "SQL Server Authentication")
_Lbl("User", 20, 328, 55)
Global $inpSqlUser = GUICtrlCreateInput("", 80, 324, 110, 23)
_Lbl("Password", 198, 328, 60)
Global $inpSqlPass = GUICtrlCreateInput("", 262, 324, 118, 23, $ES_PASSWORD)
_Lbl("Schema", 20, 358, 55)
Global $inpSchema = GUICtrlCreateInput("dbo", 80, 354, 80, 23)
Global $btnTestSql = _Btn("Test connection", 240, 354, 112, 23, 0x2067B2)
Global $ledSql = GUICtrlCreateLabel("", 362, 359, 12, 12)
_Led($ledSql, 0)

; ---- Left column: Options ----
_Section("3  |  OPTIONS", 20, 392, 360)
Global $chkClear = GUICtrlCreateCheckbox("Clear target tables before load", 20, 420, 360, 20)
GUICtrlSetTip($chkClear, "Deletes the data of the selected target tables first. Use a backup!")
Global $chkSkipDup = GUICtrlCreateCheckbox("Skip duplicate keys (append mode)", 20, 442, 360, 20)
Global $chkFkOrder = GUICtrlCreateCheckbox("Load parent tables before children (FK order)", 20, 464, 360, 20)
Global $chkEmptyNull = GUICtrlCreateCheckbox("Convert empty text to NULL when allowed", 20, 486, 360, 20)
Global $chkFallback = GUICtrlCreateCheckbox("Fill mandatory (NOT NULL) fields with safe values", 20, 508, 360, 20)
Global $chkTriggers = GUICtrlCreateCheckbox("Disable target triggers while loading", 20, 530, 360, 20)
Global $chkSafe = GUICtrlCreateCheckbox("Ortems safe mode (recommended)", 20, 552, 360, 20)
GUICtrlSetTip($chkSafe, "Adds Ortems dependency rules, orphan WO cleanup and startup-error guards (PL_0170, PL_0439, PL_0445, PL_0451).")
Global $chkBackup = GUICtrlCreateCheckbox("Back up the target database before clearing", 20, 574, 360, 20)
GUICtrlSetTip($chkBackup, "Runs BACKUP DATABASE ... COPY_ONLY into the SQL Server default backup folder.")
Global $chkValidate = GUICtrlCreateCheckbox("Validate foreign keys after the load", 20, 596, 360, 20)
Global $chkVerbose = GUICtrlCreateCheckbox("Verbose log (file only, slower)", 20, 618, 360, 20)
Global $chkRemember = GUICtrlCreateCheckbox("Remember the SQL Server password", 20, 640, 360, 20)
_Lbl("Rows per INSERT", 20, 672, 100)
Global $inpInsRows = GUICtrlCreateInput("500", 122, 668, 60, 23, $ES_NUMBER)
GUICtrlSetTip($inpInsRows, "1 to 1000. Higher = faster.")
_Lbl("Max errors", 205, 672, 70)
Global $inpMaxErr = GUICtrlCreateInput("50", 278, 668, 60, 23, $ES_NUMBER)

; ---- Right column: Tables ----
_Section("4  |  TABLES", 400, 76, 700)
_Lbl("Filter", 400, 108, 35)
Global $inpFilter = GUICtrlCreateInput("", 438, 104, 190, 23)
GUICtrlSetTip($inpFilter, "Type part of a table name. Select All / None act only on the visible tables.")
Global $btnLoad = _Btn("Load tables", 636, 104, 96, 23, 0x1F7A42)
Global $btnAll = _Btn("All", 742, 104, 42, 23, 0x5C6670)
Global $btnNone = _Btn("None", 788, 104, 48, 23, 0x5C6670)
Global $btnInvert = _Btn("Invert", 840, 104, 52, 23, 0x5C6670)
Global $btnData = _Btn("With data", 896, 104, 80, 23, 0x5C6670)
Global $lvTables = GUICtrlCreateListView("Table|Rows|Status", 400, 134, 700, 330, BitOR($LVS_REPORT, $LVS_SHOWSELALWAYS))
_GUICtrlListView_SetExtendedListViewStyle($lvTables, BitOR($LVS_EX_CHECKBOXES, $LVS_EX_FULLROWSELECT, $LVS_EX_DOUBLEBUFFER))
_GUICtrlListView_SetColumnWidth($lvTables, 0, 330)
_GUICtrlListView_SetColumnWidth($lvTables, 1, 100)
_GUICtrlListView_SetColumnWidth($lvTables, 2, 240)
Global $lblSummary = GUICtrlCreateLabel("No tables loaded. Test the Firebird connection and click Load tables.", 400, 468, 700, 18)
GUICtrlSetColor($lblSummary, 0x52606D)

; ---- Right column: Run ----
_Section("5  |  RUN", 400, 496, 700)
Global $btnRun = _Btn("RUN IMPORT", 400, 524, 170, 36, 0xFF7A18, 0xFFFFFF, 10)
Global $btnPre = _Btn("Pre-flight check", 578, 524, 130, 36, 0x2067B2)
Global $btnExport = _Btn("Export SQL scripts", 716, 524, 130, 36, 0x3E4C59)
Global $btnAbort = _Btn("Abort", 854, 524, 90, 36, 0xB42318)
_BtnEnable($btnAbort, False)
Global $prgImport = GUICtrlCreateProgress(400, 570, 700, 16)
Global $lblProgress = GUICtrlCreateLabel("Ready.", 400, 590, 700, 16)
GUICtrlSetColor($lblProgress, 0x1F2933)
Global $lblStats = GUICtrlCreateLabel("", 400, 608, 700, 16)
GUICtrlSetColor($lblStats, 0x52606D)
GUICtrlSetData($Label_Percentage, "90%")
GUICtrlSetData($Progress_Splash, 90)
Global $txtLog = GUICtrlCreateEdit("", 400, 630, 700, 86, BitOR($ES_READONLY, $ES_MULTILINE, $WS_VSCROLL))
GUICtrlSetFont($txtLog, 8, 400, 0, "Consolas")
GUICtrlSetBkColor($txtLog, 0xF7F8FA)
Global $btnOpenLog = _Btn("Open log", 400, 720, 80, 20, 0x7B8794, 0xFFFFFF, 8)
Global $btnClearLog = _Btn("Clear", 486, 720, 60, 20, 0x7B8794, 0xFFFFFF, 8)
Global $btnOpenExp = _Btn("Open export folder", 552, 720, 120, 20, 0x7B8794, 0xFFFFFF, 8)
Global $btnOpenCsv = _Btn("Open last summary", 678, 720, 120, 20, 0x7B8794, 0xFFFFFF, 8)

; ---- Footer ----
Local $idFootLine = GUICtrlCreateLabel("", 0, 748, 1120, 1)
GUICtrlSetBkColor($idFootLine, 0xE3E6EA)
Global $lblStatus = GUICtrlCreateLabel("Status: Ready", 20, 757, 760, 18)
Global $lblErr = GUICtrlCreateLabel("Errors: 0 / 50  |  Warnings: 0", 800, 757, 300, 18, $SS_RIGHT)

_LoadSettings()
GUICtrlSetData($Label_Percentage, "100%")
GUICtrlSetData($Progress_Splash, 100)
_splash("off")
GUISetState(@SW_SHOW, $hGUI)

; ---------------------------------------------------------------------------
; Main loop
; ---------------------------------------------------------------------------
Local $iMsg = 0
Local $sDropped = ""
While 1
	$iMsg = GUIGetMsg()
	Switch $iMsg
		Case 0
			_IdleTick()
			_HelpClickFallback()
			Sleep(15)

		Case $GUI_EVENT_CLOSE
			_SaveSettings()
			_Cleanup()
			Exit

		Case $GUI_EVENT_DROPPED
			$sDropped = @GUI_DragFile
			If $sDropped <> "" Then
				GUICtrlSetData($inpGdb, $sDropped)
				_CloseFirebird()
				_Led($ledFb, 0)
				_SaveSettings()
				_Log("Source file set: " & $sDropped)
			EndIf

		Case $cmbAuth
			_OnAuthChange()
			_SaveSettings()

		Case $btnHelp, $idHelpKey
			_OpenHelp()

		Case $btnBrowse
			Local $sPick = FileOpenDialog("Select Firebird GDB database file", _DirOf(GUICtrlRead($inpGdb)), "Firebird Database (*.gdb;*.fdb)|All (*.*)", 1)
			If Not @error And $sPick <> "" Then
				GUICtrlSetData($inpGdb, $sPick)
				_CloseFirebird()
				_Led($ledFb, 0)
				_SaveSettings()
			EndIf

		Case $btnTestFb
			_TestFirebird()

		Case $btnTestSql
			_TestSqlServer()

		Case $btnLoad
			_ActionLoadTables()

		Case $lvTables
			_SyncChecks()
			_UpdateSummary()

		Case $btnAll
			_SelectVisible(1)
		Case $btnNone
			_SelectVisible(0)
		Case $btnInvert
			_SelectVisible(2)
		Case $btnData
			_SelectVisible(3)

		Case $btnRun
			_RunImport()

		Case $btnPre
			_RunPreflight()

		Case $btnExport
			_RunExportSqlScripts()

		Case $btnOpenLog
			If $g_sLogFile <> "" And FileExists($g_sLogFile) Then ShellExecute($g_sLogFile)

		Case $btnClearLog
			GUICtrlSetData($txtLog, "")

		Case $btnOpenExp
			If $g_sLastExportDir <> "" And FileExists($g_sLastExportDir) Then
				ShellExecute($g_sLastExportDir)
			ElseIf FileExists(@ScriptDir & "\Export") Then
				ShellExecute(@ScriptDir & "\Export")
			EndIf

		Case $btnOpenCsv
			If $g_sLastCsv <> "" And FileExists($g_sLastCsv) Then ShellExecute($g_sLastCsv)

		Case $chkClear, $chkSkipDup, $chkFkOrder, $chkEmptyNull, $chkFallback, $chkTriggers, $chkSafe, $chkBackup, $chkValidate, $chkVerbose, $chkRemember
			_SaveSettings()
	EndSwitch
WEnd

; ===========================================================================
; UI helpers
; ===========================================================================
Func _Btn($sText, $x, $y, $w, $h, $iBg, $iFg = 0xFFFFFF, $iSize = 9)
	Local $id = GUICtrlCreateLabel($sText, $x, $y, $w, $h, BitOR($SS_CENTER, $SS_CENTERIMAGE, $SS_NOTIFY))
	GUICtrlSetBkColor($id, $iBg)
	GUICtrlSetColor($id, $iFg)
	GUICtrlSetFont($id, $iSize, 600, 0, "Segoe UI")
	GUICtrlSetCursor($id, 0)
	$g_dBtnColor.Add(String($id), $iBg)
	Return $id
EndFunc   ;==>_Btn

Func _BtnEnable($id, $bOn)
	If $bOn Then
		GUICtrlSetBkColor($id, $g_dBtnColor.Item(String($id)))
		GUICtrlSetState($id, $GUI_ENABLE)
	Else
		GUICtrlSetBkColor($id, 0xC9CED4)
		GUICtrlSetState($id, $GUI_DISABLE)
	EndIf
EndFunc   ;==>_BtnEnable

Func _Section($sText, $x, $y, $w)
	Local $id = GUICtrlCreateLabel($sText, $x, $y, $w, 18)
	GUICtrlSetFont($id, 9, 700, 0, "Segoe UI")
	GUICtrlSetColor($id, 0xE06800)
	Local $ln = GUICtrlCreateLabel("", $x, $y + 21, $w, 1)
	GUICtrlSetBkColor($ln, 0xE3E6EA)
EndFunc   ;==>_Section

Func _Lbl($sText, $x, $y, $w, $h = 18)
	Local $id = GUICtrlCreateLabel($sText, $x, $y, $w, $h)
	GUICtrlSetColor($id, 0x52606D)
	Return $id
EndFunc   ;==>_Lbl

Func _Led($id, $iState)
	Switch $iState
		Case 1
			GUICtrlSetBkColor($id, 0x2EA043)
		Case 2
			GUICtrlSetBkColor($id, 0xD92D20)
		Case Else
			GUICtrlSetBkColor($id, 0xB0B7BF)
	EndSwitch
EndFunc   ;==>_Led

Func _DirOf($sPath)
	Local $iPos = StringInStr($sPath, "\", 0, -1)
	If $iPos > 1 And FileExists(StringLeft($sPath, $iPos - 1)) Then Return StringLeft($sPath, $iPos - 1)
	Return @ScriptDir
EndFunc   ;==>_DirOf

Func _IsOn($id)
	Return (GUICtrlRead($id) = $GUI_CHECKED)
EndFunc   ;==>_IsOn

Func _SetChk($id, $bOn)
	If $bOn Then
		GUICtrlSetState($id, $GUI_CHECKED)
	Else
		GUICtrlSetState($id, $GUI_UNCHECKED)
	EndIf
EndFunc   ;==>_SetChk

Func _OnAuthChange()
	Local $iState = $GUI_DISABLE
	If GUICtrlRead($cmbAuth) = "SQL Server Authentication" Then $iState = $GUI_ENABLE
	GUICtrlSetState($inpSqlUser, $iState)
	GUICtrlSetState($inpSqlPass, $iState)
EndFunc   ;==>_OnAuthChange

Func _SetUiEnabled($bEnabled)
	Local $iState = $GUI_ENABLE
	If Not $bEnabled Then $iState = $GUI_DISABLE
	Local $aIds[28] = [$inpGdb, $inpFbServer, $inpFbPort, $inpFbUser, $inpFbPass, $inpSqlServer, $cmbDb, $cmbAuth, $inpSqlUser, $inpSqlPass, $inpSchema, _
			$chkClear, $chkSkipDup, $chkFkOrder, $chkEmptyNull, $chkFallback, $chkTriggers, $chkSafe, $chkBackup, $chkValidate, $chkVerbose, $chkRemember, _
			$inpInsRows, $inpMaxErr, $inpFilter, $lvTables, $btnHelp, $btnOpenExp]
	Local $i
	For $i = 0 To UBound($aIds) - 1
		GUICtrlSetState($aIds[$i], $iState)
	Next
	Local $aBtn[11] = [$btnBrowse, $btnTestFb, $btnTestSql, $btnLoad, $btnAll, $btnNone, $btnInvert, $btnData, $btnRun, $btnPre, $btnExport]
	For $i = 0 To UBound($aBtn) - 1
		_BtnEnable($aBtn[$i], $bEnabled)
	Next
	_BtnEnable($btnAbort, Not $bEnabled)
	If $bEnabled Then _OnAuthChange()
	GUICtrlSetState($txtLog, $GUI_ENABLE)
EndFunc   ;==>_SetUiEnabled

Func _Status($s)
	GUICtrlSetData($lblStatus, $s)
EndFunc   ;==>_Status

Func _UpdateCounters()
	GUICtrlSetData($lblErr, "Errors: " & $g_iErrorCount & " / " & $g_iMaxErrors & "  |  Warnings: " & $g_iWarningCount)
EndFunc   ;==>_UpdateCounters

Func _IdleTick()
	Local $sF = GUICtrlRead($inpFilter)
	If $sF <> $g_sLastFilter Then
		$g_sLastFilter = $sF
		_PopulateList()
	EndIf
EndFunc   ;==>_IdleTick

; Fallback: opens the help when the mouse is pressed inside the "?" area, even if the control does not report the click.
Func _HelpClickFallback()
	Local $aC = GUIGetCursorInfo($hGUI)
	If @error Or Not IsArray($aC) Then Return
	Local $bIn = ($aC[0] >= 1058 And $aC[0] <= 1102 And $aC[1] >= 12 And $aC[1] <= 48)
	If $aC[2] = 1 And $bIn Then
		If Not $g_bHelpDown Then
			$g_bHelpDown = True
			_Log("Help area clicked (control under the cursor: " & $aC[4] & ", help button: " & $btnHelp & ").")
			_OpenHelp()
		EndIf
	ElseIf $aC[2] = 0 Then
		$g_bHelpDown = False
	EndIf
EndFunc   ;==>_HelpClickFallback

Func _OpenHelp()
	_Log("Opening the help file...")
	If @Compiled Then
		FileInstall("splash.jpg", @ScriptDir & "\splash.jpg", 1)
		FileInstall("Help.html", @ScriptDir & "\Help.html", 1)
	EndIf
	Local $sHelp = @ScriptDir & "\Help.html"
	If Not FileExists($sHelp) Then
		MsgBox(262144 + 48, "Help not found", "Help.html was not found:" & @CRLF & $sHelp, 0, $hGUI)
		Return
	EndIf
	ShellExecute($sHelp)
	If @error Then
		Run(@ComSpec & ' /c start "" "' & $sHelp & '"', @ScriptDir, @SW_HIDE)
	EndIf
EndFunc   ;==>_OpenHelp

Func _RequestAbort()
	If MsgBox(262144 + 36, "Abort", "Do you really want to ABORT the running process?", 0, $hGUI) = 6 Then
		$g_bAbort = True
		_Log("ABORT requested by user. Stopping as soon as possible...")
		_Status("Status: Abort requested...")
	EndIf
EndFunc   ;==>_RequestAbort

; Keeps the window alive during long work (called once per block, not once per row).
Func _PumpGui()
	Local $m = GUIGetMsg()
	If $m = $btnAbort Or $m = $GUI_EVENT_CLOSE Then _RequestAbort()
EndFunc   ;==>_PumpGui

; ===========================================================================
; Settings
; ===========================================================================
Func _LoadSettings()
	GUICtrlSetData($inpGdb, IniRead($g_sIniPath, "Firebird", "GdbPath", ""))
	GUICtrlSetData($inpFbServer, IniRead($g_sIniPath, "Firebird", "Server", "localhost"))
	GUICtrlSetData($inpFbPort, IniRead($g_sIniPath, "Firebird", "Port", "3050"))
	GUICtrlSetData($inpFbUser, IniRead($g_sIniPath, "Firebird", "User", "SYSDBA"))
	GUICtrlSetData($inpFbPass, IniRead($g_sIniPath, "Firebird", "Password", "masterkey"))

	GUICtrlSetData($inpSqlServer, IniRead($g_sIniPath, "SQLServer", "Server", ""))
	Local $sDb = IniRead($g_sIniPath, "SQLServer", "Database", "")
	GUICtrlSetData($cmbDb, $sDb, $sDb)
	GUICtrlSetData($inpSchema, IniRead($g_sIniPath, "SQLServer", "Schema", "dbo"))
	GUICtrlSetData($cmbAuth, IniRead($g_sIniPath, "SQLServer", "Authentication", "Windows Authentication"))
	GUICtrlSetData($inpSqlUser, IniRead($g_sIniPath, "SQLServer", "User", ""))
	GUICtrlSetData($inpSqlPass, IniRead($g_sIniPath, "SQLServer", "Password", ""))

	_SetChk($chkClear, IniRead($g_sIniPath, "Options", "ClearBeforeLoad", "0") = "1")
	_SetChk($chkSkipDup, IniRead($g_sIniPath, "Options", "SkipDuplicatePK", "1") = "1")
	_SetChk($chkFkOrder, IniRead($g_sIniPath, "Options", "OrderByFK", "1") = "1")
	_SetChk($chkEmptyNull, IniRead($g_sIniPath, "Options", "EmptyStringAsNull", "1") = "1")
	_SetChk($chkFallback, IniRead($g_sIniPath, "Options", "FallbackNotNull", "1") = "1")
	_SetChk($chkTriggers, IniRead($g_sIniPath, "Options", "DisableTriggers", "1") = "1")
	_SetChk($chkSafe, IniRead($g_sIniPath, "Options", "OrtemsStartupSanitizer", "1") = "1")
	_SetChk($chkBackup, IniRead($g_sIniPath, "Options", "BackupBeforeClear", "0") = "1")
	_SetChk($chkValidate, IniRead($g_sIniPath, "Options", "ValidateFK", "0") = "1")
	_SetChk($chkVerbose, IniRead($g_sIniPath, "Options", "VerboseMode", "0") = "1")
	_SetChk($chkRemember, IniRead($g_sIniPath, "SQLServer", "RememberPassword", "0") = "1")
	GUICtrlSetData($inpInsRows, IniRead($g_sIniPath, "Options", "InsertRows", "500"))
	GUICtrlSetData($inpMaxErr, IniRead($g_sIniPath, "Options", "MaxErrors", "50"))
	$g_sStockTokens = IniRead($g_sIniPath, "Ortems", "QuarantineStockTokens", $g_sStockTokens)
	_OnAuthChange()
	_ReadNumericOptions()
	_UpdateCounters()
EndFunc   ;==>_LoadSettings

Func _SaveSettings()
	IniWrite($g_sIniPath, "Firebird", "GdbPath", GUICtrlRead($inpGdb))
	IniWrite($g_sIniPath, "Firebird", "Server", GUICtrlRead($inpFbServer))
	IniWrite($g_sIniPath, "Firebird", "Port", GUICtrlRead($inpFbPort))
	IniWrite($g_sIniPath, "Firebird", "User", GUICtrlRead($inpFbUser))
	IniWrite($g_sIniPath, "Firebird", "Password", GUICtrlRead($inpFbPass))

	IniWrite($g_sIniPath, "SQLServer", "Server", GUICtrlRead($inpSqlServer))
	IniWrite($g_sIniPath, "SQLServer", "Database", GUICtrlRead($cmbDb))
	IniWrite($g_sIniPath, "SQLServer", "Schema", GUICtrlRead($inpSchema))
	IniWrite($g_sIniPath, "SQLServer", "Authentication", GUICtrlRead($cmbAuth))
	IniWrite($g_sIniPath, "SQLServer", "User", GUICtrlRead($inpSqlUser))
	IniWrite($g_sIniPath, "SQLServer", "RememberPassword", _IIf(_IsOn($chkRemember), "1", "0"))
	IniWrite($g_sIniPath, "SQLServer", "Password", _IIf(_IsOn($chkRemember), GUICtrlRead($inpSqlPass), ""))

	IniWrite($g_sIniPath, "Options", "ClearBeforeLoad", _IIf(_IsOn($chkClear), "1", "0"))
	IniWrite($g_sIniPath, "Options", "SkipDuplicatePK", _IIf(_IsOn($chkSkipDup), "1", "0"))
	IniWrite($g_sIniPath, "Options", "OrderByFK", _IIf(_IsOn($chkFkOrder), "1", "0"))
	IniWrite($g_sIniPath, "Options", "EmptyStringAsNull", _IIf(_IsOn($chkEmptyNull), "1", "0"))
	IniWrite($g_sIniPath, "Options", "FallbackNotNull", _IIf(_IsOn($chkFallback), "1", "0"))
	IniWrite($g_sIniPath, "Options", "DisableTriggers", _IIf(_IsOn($chkTriggers), "1", "0"))
	IniWrite($g_sIniPath, "Options", "OrtemsStartupSanitizer", _IIf(_IsOn($chkSafe), "1", "0"))
	IniWrite($g_sIniPath, "Options", "BackupBeforeClear", _IIf(_IsOn($chkBackup), "1", "0"))
	IniWrite($g_sIniPath, "Options", "ValidateFK", _IIf(_IsOn($chkValidate), "1", "0"))
	IniWrite($g_sIniPath, "Options", "VerboseMode", _IIf(_IsOn($chkVerbose), "1", "0"))
	IniWrite($g_sIniPath, "Options", "InsertRows", GUICtrlRead($inpInsRows))
	IniWrite($g_sIniPath, "Options", "MaxErrors", GUICtrlRead($inpMaxErr))
	IniWrite($g_sIniPath, "Ortems", "QuarantineStockTokens", $g_sStockTokens)
	_ReadNumericOptions()
EndFunc   ;==>_SaveSettings

Func _ReadNumericOptions()
	$g_iInsertRows = Int(GUICtrlRead($inpInsRows))
	If $g_iInsertRows < 1 Then $g_iInsertRows = 500
	If $g_iInsertRows > 1000 Then $g_iInsertRows = 1000
	$g_iMaxErrors = Int(GUICtrlRead($inpMaxErr))
	If $g_iMaxErrors < 1 Then $g_iMaxErrors = 50
	$g_bVerboseMode = _IsOn($chkVerbose)
	$g_bOrtemsSafe = _IsOn($chkSafe)
EndFunc   ;==>_ReadNumericOptions

Func _IIf($bCond, $vTrue, $vFalse)
	If $bCond Then Return $vTrue
	Return $vFalse
EndFunc   ;==>_IIf

; ===========================================================================
; Logging / status / progress
; ===========================================================================
Func _NowStamp()
	Return @YEAR & "-" & @MON & "-" & @MDAY & " " & @HOUR & ":" & @MIN & ":" & @SEC
EndFunc   ;==>_NowStamp

Func _FileStamp()
	Return @YEAR & @MON & @MDAY & "_" & @HOUR & @MIN & @SEC
EndFunc   ;==>_FileStamp

Func _StartLog($sPrefix)
	Local $sLogDir = @ScriptDir & "\log"
	If Not FileExists($sLogDir) Then DirCreate($sLogDir)
	_CloseLog()
	$g_sLogFile = $sLogDir & "\" & $sPrefix & "_" & _FileStamp() & ".log"
	$g_hLog = FileOpen($g_sLogFile, 1 + 8 + 128)
EndFunc   ;==>_StartLog

Func _CloseLog()
	If $g_hLog <> -1 Then FileClose($g_hLog)
	$g_hLog = -1
EndFunc   ;==>_CloseLog

Func _Log($s)
	Local $sNow = _NowStamp()
	If $g_hLog <> -1 Then FileWrite($g_hLog, $sNow & "  " & $s & @CRLF)
	_GuiLogAppend(StringMid($sNow, 12) & "  " & $s & @CRLF)
EndFunc   ;==>_Log

Func _GuiLogAppend($s)
	If _GUICtrlEdit_GetTextLen($txtLog) > 30000 Then GUICtrlSetData($txtLog, "")
	_GUICtrlEdit_AppendText($txtLog, $s)
	_GUICtrlEdit_Scroll($txtLog, $SB_SCROLLCARET)
EndFunc   ;==>_GuiLogAppend

Func _Verbose($s)
	If Not $g_bVerboseMode Then Return
	If $g_hLog <> -1 Then FileWrite($g_hLog, _NowStamp() & "  VERBOSE: " & $s & @CRLF)
EndFunc   ;==>_Verbose

Func _VerboseSql($sContext, $sSql)
	If Not $g_bVerboseMode Then Return
	_Verbose("SQL [" & $sContext & "] " & _Shorten(StringReplace($sSql, @CRLF, " "), $g_iVerboseSqlMaxChars))
EndFunc   ;==>_VerboseSql

Func _Warn($s)
	$g_iWarningCount += 1
	_UpdateCounters()
	_Log("WARNING: " & $s)
EndFunc   ;==>_Warn

Func _CountError()
	$g_iErrorCount += 1
	_UpdateCounters()
	If $g_bRunning And $g_iErrorCount >= $g_iMaxErrors And Not $g_bAbort Then
		$g_bAbort = True
		_Log("MaxErrors reached (" & $g_iMaxErrors & "). Auto-aborting...")
		_Status("Status: Auto-abort due to too many errors.")
	EndIf
EndFunc   ;==>_CountError

Func _Shorten($sText, $iMax)
	If StringLen($sText) <= $iMax Then Return $sText
	Return StringLeft($sText, $iMax) & " ...[truncated]"
EndFunc   ;==>_Shorten

Func _IsNull($v)
	Return (VarGetType($v) = "Null")
EndFunc   ;==>_IsNull

Func _Num($n)
	Return StringRegExpReplace(String(Int($n)), "(\d)(?=(\d{3})+$)", "$1,")
EndFunc   ;==>_Num

Func _RowsText($n)
	If $n < 0 Then Return "?"
	Return _Num($n)
EndFunc   ;==>_RowsText

Func _Fmt($iMs)
	Local $iSec = Int($iMs / 1000)
	Return StringFormat("%02d:%02d:%02d", Int($iSec / 3600), Int(Mod($iSec, 3600) / 60), Mod($iSec, 60))
EndFunc   ;==>_Fmt

Func _ProgressReset($sText = "Ready.")
	$g_iLastPct = -1
	$g_iRowsDoneTotal = 0
	$g_iRowsPlanned = 0
	$g_sProgText = $sText
	$g_hUiTimer = TimerInit()
	GUICtrlSetData($prgImport, 0)
	GUICtrlSetData($lblProgress, $sText)
	GUICtrlSetData($lblStats, "")
EndFunc   ;==>_ProgressReset

Func _ProgressUpdate($bForce = False)
	If Not $bForce And TimerDiff($g_hUiTimer) < 200 Then Return
	$g_hUiTimer = TimerInit()
	Local $iPct = 0
	Local $iMs = Int(TimerDiff($g_hRunTimer))
	Local $sEta = "--:--:--"
	Local $iRate = 0
	Local $iLeft = 0
	If $g_iRowsPlanned > 0 Then $iPct = Int(($g_iRowsDoneTotal * 100) / $g_iRowsPlanned)
	If $iPct > 100 Then $iPct = 100
	If $iPct <> $g_iLastPct Then
		GUICtrlSetData($prgImport, $iPct)
		$g_iLastPct = $iPct
	EndIf
	GUICtrlSetData($lblProgress, $iPct & "%   " & $g_sProgText)
	If $iMs > 1500 And $g_iRowsDoneTotal > 0 Then
		$iRate = Int($g_iRowsDoneTotal / ($iMs / 1000))
		If $iRate > 0 And $g_iRowsPlanned > $g_iRowsDoneTotal Then
			$iLeft = $g_iRowsPlanned - $g_iRowsDoneTotal
			$sEta = _Fmt(($iLeft / $iRate) * 1000)
		EndIf
	EndIf
	GUICtrlSetData($lblStats, "Elapsed " & _Fmt($iMs) & "    |    Speed " & _Num($iRate) & " rows/s    |    ETA " & $sEta & "    |    Inserted " & _Num($g_iInsertedRows) & "    |    Skipped " & _Num($g_iSkippedDuplicates + $g_iSkippedRows))
EndFunc   ;==>_ProgressUpdate

Func _KeepAwake($bOn)
	If $bOn Then
		DllCall("kernel32.dll", "dword", "SetThreadExecutionState", "dword", 0x80000001)
	Else
		DllCall("kernel32.dll", "dword", "SetThreadExecutionState", "dword", 0x80000000)
	EndIf
EndFunc   ;==>_KeepAwake

; ===========================================================================
; Result / report window
; ===========================================================================
Func _ShowReport($sTitle, $sText, $sHeadline = "")
	Local $hRep = GUICreate($sTitle, 760, 560, -1, -1, BitOR($WS_CAPTION, $WS_SYSMENU, $WS_SIZEBOX), -1, $hGUI)
	GUISetBkColor(0xFFFFFF, $hRep)
	GUISetFont(9, 400, 0, "Segoe UI", $hRep)
	Local $idBar = GUICtrlCreateLabel("", 0, 0, 760, 6)
	GUICtrlSetBkColor($idBar, 0xFF7A18)
	GUICtrlSetResizing($idBar, $GUI_DOCKTOP + $GUI_DOCKLEFT + $GUI_DOCKRIGHT + $GUI_DOCKHEIGHT)
	Local $idHead = GUICtrlCreateLabel($sHeadline, 16, 16, 728, 28)
	GUICtrlSetFont($idHead, 13, 700, 0, "Segoe UI")
	GUICtrlSetResizing($idHead, $GUI_DOCKTOP + $GUI_DOCKLEFT + $GUI_DOCKRIGHT + $GUI_DOCKHEIGHT)
	Local $idEdit = GUICtrlCreateEdit($sText, 16, 52, 728, 450, BitOR($ES_READONLY, $ES_MULTILINE, $WS_VSCROLL, $WS_HSCROLL))
	_GUICtrlEdit_SetLimitText($idEdit, 2147483647)
	GUICtrlSetFont($idEdit, 9, 400, 0, "Consolas")
	GUICtrlSetBkColor($idEdit, 0xF7F8FA)
	GUICtrlSetResizing($idEdit, $GUI_DOCKLEFT + $GUI_DOCKRIGHT + $GUI_DOCKTOP + $GUI_DOCKBOTTOM)
	Local $idCopy = _Btn("Copy", 520, 514, 70, 30, 0x5C6670)
	Local $idLog = _Btn("Open log", 596, 514, 70, 30, 0x2067B2)
	Local $idOk = _Btn("Close", 672, 514, 72, 30, 0xFF7A18)
	GUICtrlSetResizing($idCopy, $GUI_DOCKRIGHT + $GUI_DOCKBOTTOM + $GUI_DOCKSIZE)
	GUICtrlSetResizing($idLog, $GUI_DOCKRIGHT + $GUI_DOCKBOTTOM + $GUI_DOCKSIZE)
	GUICtrlSetResizing($idOk, $GUI_DOCKRIGHT + $GUI_DOCKBOTTOM + $GUI_DOCKSIZE)
	GUISetState(@SW_SHOW, $hRep)
	Local $m
	While 1
		$m = GUIGetMsg()
		Switch $m
			Case $GUI_EVENT_CLOSE, $idOk
				ExitLoop
			Case $idCopy
				ClipPut($sText)
			Case $idLog
				If $g_sLogFile <> "" And FileExists($g_sLogFile) Then ShellExecute($g_sLogFile)
			Case 0
				Sleep(20)
		EndSwitch
	WEnd
	GUIDelete($hRep)
	GUISwitch($hGUI)
EndFunc   ;==>_ShowReport

; ===========================================================================
; Table list (master data + filtered ListView)
; ===========================================================================
Func _ActionLoadTables()
	_SaveSettings()
	_Status("Status: Loading Firebird tables...")
	_CloseFirebird()
	If Not _OpenFirebird() Then
		_Led($ledFb, 2)
		_Status("Status: Cannot load tables. Firebird connection failed.")
		Return
	EndIf
	_Led($ledFb, 1)
	Local $aT = _ListFirebirdTables()
	If @error Or UBound($aT) = 0 Then
		_Log("No user tables found (or the query failed).")
		_Status("Status: No tables found.")
		Return
	EndIf

	Local $n = UBound($aT)
	Local $i
	ReDim $g_aTbl[$n]
	ReDim $g_aTblRows[$n]
	ReDim $g_aTblChk[$n]
	ReDim $g_aTblStat[$n]
	$g_dTblIdx.RemoveAll()
	For $i = 0 To $n - 1
		$g_aTbl[$i] = $aT[$i]
		$g_aTblRows[$i] = -1
		$g_aTblChk[$i] = False
		$g_aTblStat[$i] = ""
		$g_dTblIdx.Add(StringUpper($aT[$i]), $i)
	Next
	GUICtrlSetData($inpFilter, "")
	$g_sLastFilter = ""
	_PopulateList()
	_Log("Loaded " & $n & " tables from Firebird. Counting rows...")
	_CountSourceRows()
	_PopulateList()
	_Status("Status: " & $n & " tables loaded.")
EndFunc   ;==>_ActionLoadTables

Func _CountSourceRows()
	Local $i, $iTot = 0
	Local $n = UBound($g_aTbl)
	$g_bAbort = False
	$g_bRunning = True
	_SetUiEnabled(False)
	For $i = 0 To $n - 1
		_PumpGui()
		If $g_bAbort Then ExitLoop
		If Mod($i, 5) = 0 Then
			GUICtrlSetData($lblProgress, "Counting rows... " & ($i + 1) & " / " & $n & "  (" & $g_aTbl[$i] & ")")
			GUICtrlSetData($prgImport, Int(($i * 100) / $n))
		EndIf
		$g_aTblRows[$i] = _GetFirebirdRowCount($g_aTbl[$i])
		If $g_aTblRows[$i] > 0 Then $iTot += $g_aTblRows[$i]
	Next
	$g_bRunning = False
	$g_bAbort = False
	_SetUiEnabled(True)
	GUICtrlSetData($prgImport, 0)
	GUICtrlSetData($lblProgress, "Ready.   Total source rows: " & _Num($iTot))
EndFunc   ;==>_CountSourceRows

Func _SyncChecks()
	Local $n = _GUICtrlListView_GetItemCount($lvTables)
	Local $i, $k
	For $i = 0 To $n - 1
		$k = StringUpper(_GUICtrlListView_GetItemText($lvTables, $i, 0))
		If $g_dTblIdx.Exists($k) Then $g_aTblChk[$g_dTblIdx.Item($k)] = _GUICtrlListView_GetItemChecked($lvTables, $i)
	Next
EndFunc   ;==>_SyncChecks

Func _PopulateList()
	_SyncChecks()
	Local $sF = StringUpper(StringStripWS(GUICtrlRead($inpFilter), 3))
	Local $i, $idx
	_GUICtrlListView_BeginUpdate($lvTables)
	_GUICtrlListView_DeleteAllItems($lvTables)
	$g_dVisIdx.RemoveAll()
	For $i = 0 To UBound($g_aTbl) - 1
		If $sF <> "" And StringInStr(StringUpper($g_aTbl[$i]), $sF) = 0 Then ContinueLoop
		$idx = _GUICtrlListView_AddItem($lvTables, $g_aTbl[$i])
		_GUICtrlListView_AddSubItem($lvTables, $idx, _RowsText($g_aTblRows[$i]), 1)
		_GUICtrlListView_AddSubItem($lvTables, $idx, $g_aTblStat[$i], 2)
		If $g_aTblChk[$i] Then _GUICtrlListView_SetItemChecked($lvTables, $idx, True)
		$g_dVisIdx.Add(StringUpper($g_aTbl[$i]), $idx)
	Next
	_GUICtrlListView_EndUpdate($lvTables)
	_UpdateSummary()
EndFunc   ;==>_PopulateList

Func _UpdateSummary()
	Local $i, $iSel = 0, $iRows = 0
	For $i = 0 To UBound($g_aTbl) - 1
		If $g_aTblChk[$i] Then
			$iSel += 1
			If $g_aTblRows[$i] > 0 Then $iRows += $g_aTblRows[$i]
		EndIf
	Next
	If UBound($g_aTbl) = 0 Then
		GUICtrlSetData($lblSummary, "No tables loaded. Test the Firebird connection and click Load tables.")
	Else
		GUICtrlSetData($lblSummary, UBound($g_aTbl) & " tables   |   " & $g_dVisIdx.Count & " shown   |   " & $iSel & " selected   |   " & _Num($iRows) & " rows selected")
	EndIf
EndFunc   ;==>_UpdateSummary

; $iMode: 1 = check all visible, 0 = uncheck all visible, 2 = invert visible, 3 = only tables with data
Func _SelectVisible($iMode)
	_SyncChecks()
	Local $n = _GUICtrlListView_GetItemCount($lvTables)
	Local $i, $k, $m, $bNew
	_GUICtrlListView_BeginUpdate($lvTables)
	For $i = 0 To $n - 1
		$k = StringUpper(_GUICtrlListView_GetItemText($lvTables, $i, 0))
		If Not $g_dTblIdx.Exists($k) Then ContinueLoop
		$m = $g_dTblIdx.Item($k)
		Switch $iMode
			Case 1
				$bNew = True
			Case 0
				$bNew = False
			Case 2
				$bNew = Not $g_aTblChk[$m]
			Case Else
				$bNew = ($g_aTblRows[$m] <> 0)
		EndSwitch
		$g_aTblChk[$m] = $bNew
		_GUICtrlListView_SetItemChecked($lvTables, $i, $bNew)
	Next
	_GUICtrlListView_EndUpdate($lvTables)
	_UpdateSummary()
EndFunc   ;==>_SelectVisible

Func _GetCheckedTables()
	_SyncChecks()
	Local $a[0]
	Local $i
	For $i = 0 To UBound($g_aTbl) - 1
		If $g_aTblChk[$i] Then _Append1D($a, $g_aTbl[$i])
	Next
	Return $a
EndFunc   ;==>_GetCheckedTables

Func _SetTableStatus($sName, $sText)
	Local $k = StringUpper($sName)
	If $g_dTblIdx.Exists($k) Then $g_aTblStat[$g_dTblIdx.Item($k)] = $sText
	If $g_dVisIdx.Exists($k) Then _GUICtrlListView_SetItemText($lvTables, $g_dVisIdx.Item($k), $sText, 2)
EndFunc   ;==>_SetTableStatus

Func _MarkTableChecked($sName)
	Local $k = StringUpper($sName)
	If $g_dTblIdx.Exists($k) Then $g_aTblChk[$g_dTblIdx.Item($k)] = True
	If $g_dVisIdx.Exists($k) Then _GUICtrlListView_SetItemChecked($lvTables, $g_dVisIdx.Item($k), True)
EndFunc   ;==>_MarkTableChecked

Func _ResetStatuses()
	Local $i
	For $i = 0 To UBound($g_aTbl) - 1
		$g_aTblStat[$i] = ""
	Next
	_PopulateList()
EndFunc   ;==>_ResetStatuses

Func _Append1D(ByRef $a, $v)
	ReDim $a[UBound($a) + 1]
	$a[UBound($a) - 1] = $v
EndFunc   ;==>_Append1D

Func _AppendUniqueText(ByRef $a, $sVal)
	Local $s = String($sVal)
	If $s = "" Then Return
	Local $i
	For $i = 0 To UBound($a) - 1
		If StringUpper($a[$i]) = StringUpper($s) Then Return
	Next
	_Append1D($a, $s)
EndFunc   ;==>_AppendUniqueText

Func _ArrayHasTable(ByRef $aTables, $sTable)
	Local $sNeed = StringUpper(StringStripWS($sTable, 3))
	Local $i
	For $i = 0 To UBound($aTables) - 1
		If StringUpper(StringStripWS($aTables[$i], 3)) = $sNeed Then Return True
	Next
	Return False
EndFunc   ;==>_ArrayHasTable

Func _ArrayHasAnyTable(ByRef $aTables, $sPipeList)
	Local $a = StringSplit($sPipeList, "|", 2)
	Local $i
	For $i = 0 To UBound($a) - 1
		If _ArrayHasTable($aTables, $a[$i]) Then Return True
	Next
	Return False
EndFunc   ;==>_ArrayHasAnyTable

; ===========================================================================
; COM / ADO plumbing
; ===========================================================================
Func _ComErrHandler($oError)
	Local $msg = "COM ERROR: " & $oError.windescription & " | Number: " & Hex($oError.number) & " | Source: " & $oError.source & " | Line: " & $oError.scriptline
	If $g_bInSqlExec Then
		$g_bComError = True
		$g_sLastComError = $msg
		Return
	EndIf
	If $g_bQuietCom Then Return
	_Log($msg)
EndFunc   ;==>_ComErrHandler

Func _AdoHasRealError($oConn)
	If Not IsObj($oConn) Then Return False
	Local $iCnt = $oConn.Errors.Count
	If $iCnt = 0 Then Return False
	Local $i, $e
	For $i = 0 To $iCnt - 1
		$e = $oConn.Errors.Item($i)
		If StringLeft(String($e.SQLState), 2) <> "01" Then Return True
	Next
	Return False
EndFunc   ;==>_AdoHasRealError

Func _CollectAdoErrors($oConn)
	$g_sLastAdoErrorText = ""
	If Not IsObj($oConn) Then Return ""
	Local $sNative = ""
	Local $i, $e, $n
	For $i = 0 To $oConn.Errors.Count - 1
		$e = $oConn.Errors.Item($i)
		$n = $e.NativeError
		$sNative &= String($n) & "|"
		$g_sLastAdoErrorText &= String($e.Description) & " [SQLState " & $e.SQLState & ", native " & $n & "]" & @CRLF
	Next
	$oConn.Errors.Clear()
	Return $sNative
EndFunc   ;==>_CollectAdoErrors

Func _FbQuery($sSql, $sContext = "Firebird query")
	$g_sCurrentSql = $sSql
	$g_bComError = False
	$g_sLastComError = ""
	If IsObj($g_oFbConn) Then $g_oFbConn.Errors.Clear()
	_VerboseSql("FIREBIRD " & $sContext, $sSql)
	$g_bInSqlExec = True
	Local $rs = $g_oFbConn.Execute($sSql)
	Local $iErr = @error
	$g_bInSqlExec = False
	If $iErr Or $g_bComError Or _AdoHasRealError($g_oFbConn) Then
		_CollectAdoErrors($g_oFbConn)
		_Log("Firebird query failed (" & $sContext & "): " & StringStripWS(StringReplace($g_sLastAdoErrorText, @CRLF, " "), 7))
		_Log("Last Firebird SQL: " & _Shorten($sSql, 500))
		Return SetError(1, 0, 0)
	EndIf
	Return SetError(0, 0, $rs)
EndFunc   ;==>_FbQuery

Func _SqlQuery($sSql, $bCountError = False)
	$g_sCurrentSql = $sSql
	$g_bComError = False
	$g_sLastComError = ""
	If IsObj($g_oSqlConn) Then $g_oSqlConn.Errors.Clear()
	_VerboseSql("QUERY", $sSql)
	$g_bInSqlExec = True
	Local $rs = $g_oSqlConn.Execute($sSql)
	Local $iErr = @error
	$g_bInSqlExec = False
	If $iErr Or $g_bComError Or _AdoHasRealError($g_oSqlConn) Then
		_CollectAdoErrors($g_oSqlConn)
		_Log("SQL query failed: " & StringStripWS(StringReplace($g_sLastAdoErrorText, @CRLF, " "), 7))
		_Log("Last SQL: " & _Shorten($sSql, 500))
		If $bCountError Then _CountError()
		Return SetError(1, 0, 0)
	EndIf
	Return SetError(0, 0, $rs)
EndFunc   ;==>_SqlQuery

; Executes a statement that returns no rows. Silent mode: $bCountError=False, $bLogError=False.
Func _SqlExec($sSql, $bCountError = True, $bLogError = True, $bDupIsOk = False)
	$g_sCurrentSql = $sSql
	$g_bComError = False
	$g_sLastComError = ""
	$g_sLastAdoErrorText = ""
	$g_sLastNative = ""
	$g_bLastSqlExecFailed = False
	If IsObj($g_oSqlConn) Then $g_oSqlConn.Errors.Clear()
	If $g_bVerboseMode Then _VerboseSql("EXECUTE", $sSql)
	Local $hT = TimerInit()
	$g_bInSqlExec = True
	$g_oSqlConn.Execute($sSql)
	Local $iErr = @error
	$g_bInSqlExec = False

	If $iErr Or $g_bComError Or _AdoHasRealError($g_oSqlConn) Then
		Local $sNative = _CollectAdoErrors($g_oSqlConn)
		Local $bDup = (StringInStr($sNative, "2627|") > 0 Or StringInStr($sNative, "2601|") > 0)
		$g_sLastNative = $sNative
		$g_bLastSqlExecFailed = True
		If Not ($bDupIsOk And $bDup) Then
			If $bLogError Then
				If $g_sLastComError <> "" Then _Log($g_sLastComError)
				_Log("SQL error: " & StringStripWS(StringReplace($g_sLastAdoErrorText, @CRLF, " "), 7))
				_Log("Last SQL: " & _Shorten($sSql, 500))
			EndIf
			If $bCountError Then _CountError()
		EndIf
		If $g_bVerboseMode Then _Verbose("EXECUTE FAILED ms=" & Int(TimerDiff($hT)) & " native=" & $sNative)
		Return SetError(1, 0, $sNative)
	EndIf
	If $g_bVerboseMode Then _Verbose("EXECUTE OK ms=" & Int(TimerDiff($hT)))
	Return SetError(0, 0, "")
EndFunc   ;==>_SqlExec

; ===========================================================================
; Connections
; ===========================================================================
Func _OpenFirebird()
	If IsObj($g_oFbConn) Then Return True
	Local $sGdb = GUICtrlRead($inpGdb)
	Local $sServer = StringStripWS(GUICtrlRead($inpFbServer), 3)
	Local $sPort = StringStripWS(GUICtrlRead($inpFbPort), 3)
	If $sServer = "" Then $sServer = "localhost"
	If $sPort = "" Then $sPort = "3050"
	Local $bLocal = ($sServer = "localhost" Or $sServer = "127.0.0.1")
	If $sGdb = "" Or ($bLocal And Not FileExists($sGdb)) Then
		_Log("ERROR: Invalid GDB file path.")
		Return False
	EndIf
	Local $sConn = "Driver={Firebird/InterBase(r) driver};Dbname=" & $sServer & "/" & $sPort & ":" & $sGdb & ";Uid=" & GUICtrlRead($inpFbUser) & ";Pwd=" & GUICtrlRead($inpFbPass) & ";"
	Local $oConn = ObjCreate("ADODB.Connection")
	If Not IsObj($oConn) Then
		_Log("ERROR: ADODB is not available on this computer.")
		Return False
	EndIf
	$oConn.ConnectionTimeout = 15
	$oConn.CommandTimeout = 0
	$g_bQuietCom = True
	$oConn.Open($sConn)
	Local $iErr = @error
	$g_bQuietCom = False
	If $iErr Or $oConn.State <> 1 Then
		_Log("ERROR: Firebird connection failed. Check the ODBC driver 'Firebird/InterBase(r) driver', server, port and credentials.")
		Return False
	EndIf
	$g_oFbConn = $oConn
	Return True
EndFunc   ;==>_OpenFirebird

Func _CloseFirebird()
	If IsObj($g_oFbConn) Then $g_oFbConn.Close()
	$g_oFbConn = 0
	$g_dFbTables = 0
	$g_dFbColCache = 0
EndFunc   ;==>_CloseFirebird

Func _CloseSqlServer()
	If IsObj($g_oSqlConn) Then $g_oSqlConn.Close()
	$g_oSqlConn = 0
	$g_dTgtTables = 0
EndFunc   ;==>_CloseSqlServer

Func _OpenSqlServer($sDbOverride = "")
	If IsObj($g_oSqlConn) And $sDbOverride = "" Then Return True
	Local $sServer = StringStripWS(GUICtrlRead($inpSqlServer), 3)
	Local $sDb = StringStripWS(GUICtrlRead($cmbDb), 3)
	If $sDbOverride <> "" Then $sDb = $sDbOverride
	Local $sAuth = GUICtrlRead($cmbAuth)
	If $sServer = "" Or $sDb = "" Then
		_Log("ERROR: Please fill the SQL Server and Database fields.")
		Return False
	EndIf
	If $sAuth = "SQL Server Authentication" And GUICtrlRead($inpSqlUser) = "" Then
		_Log("ERROR: Please fill the SQL user (SQL Server Authentication).")
		Return False
	EndIf
	_CloseSqlServer()

	Local $aDrv[4] = ["ODBC Driver 18 for SQL Server", "ODBC Driver 17 for SQL Server", "SQL Server Native Client 11.0", "SQL Server"]
	Local $i, $sConn, $oConn, $iErr
	For $i = 0 To 3
		$sConn = "Driver={" & $aDrv[$i] & "};Server=" & $sServer & ";Database=" & $sDb & ";"
		If $sAuth = "Windows Authentication" Then
			$sConn &= "Trusted_Connection=yes;"
		Else
			$sConn &= "UID=" & GUICtrlRead($inpSqlUser) & ";PWD=" & GUICtrlRead($inpSqlPass) & ";"
		EndIf
		If $i = 0 Then $sConn &= "TrustServerCertificate=yes;"
		$oConn = ObjCreate("ADODB.Connection")
		If Not IsObj($oConn) Then ExitLoop
		$oConn.ConnectionTimeout = 15
		$oConn.CommandTimeout = 0
		$g_bQuietCom = True
		$oConn.Open($sConn)
		$iErr = @error
		$g_bQuietCom = False
		If Not $iErr And $oConn.State = 1 Then
			$g_oSqlConn = $oConn
			$g_sSqlDriverUsed = $aDrv[$i]
			_SqlExec("SET NOCOUNT ON; SET DATEFORMAT ymd;", False, False)
			Return True
		EndIf
	Next
	_Log("ERROR: SQL Server connection failed. Check server, database, login and that an ODBC driver for SQL Server is installed.")
	Return False
EndFunc   ;==>_OpenSqlServer

Func _TestFirebird()
	_SaveSettings()
	_Status("Status: Testing Firebird connection...")
	_CloseFirebird()
	If _OpenFirebird() Then
		_Led($ledFb, 1)
		_Log("Firebird connection OK.")
		_Status("Status: Firebird connection OK.")
	Else
		_Led($ledFb, 2)
		_Status("Status: Firebird connection FAILED.")
	EndIf
EndFunc   ;==>_TestFirebird

Func _TestSqlServer()
	_SaveSettings()
	_Status("Status: Testing SQL Server connection...")
	_CloseSqlServer()
	Local $sDb = StringStripWS(GUICtrlRead($cmbDb), 3)
	Local $bDbBlank = ($sDb = "")
	Local $sSchema = GUICtrlRead($inpSchema)
	If $sSchema = "" Then $sSchema = "dbo"
	If Not _OpenSqlServer(_IIf($bDbBlank, "master", "")) Then
		_Led($ledSql, 2)
		_Status("Status: SQL Server connection FAILED.")
		Return
	EndIf
	_Led($ledSql, 1)
	Local $rs = _SqlQuery("SELECT TOP 1 CAST(@@VERSION AS NVARCHAR(200))")
	If Not @error And IsObj($rs) And Not $rs.EOF Then
		_Log("SQL Server connection OK (" & $g_sSqlDriverUsed & "). " & StringReplace(StringLeft(String($rs.Fields(0).Value), 60), @LF, " "))
	EndIf

	; Fill the database list
	$rs = _SqlQuery("SELECT name FROM sys.databases WHERE HAS_DBACCESS(name) = 1 AND database_id > 4 ORDER BY name")
	If Not @error And IsObj($rs) Then
		Local $sList = ""
		While Not $rs.EOF
			$sList &= "|" & String($rs.Fields(0).Value)
			$rs.MoveNext()
		WEnd
		If $sList <> "" Then
			GUICtrlSetData($cmbDb, $sList, $sDb)
			If $sDb <> "" Then _GUICtrlComboBox_SetEditText($cmbDb, $sDb)
		EndIf
	EndIf
	If $bDbBlank Then
		_Log("Select the target database in the Database list.")
		_Status("Status: Server OK. Choose the target database.")
		Return
	EndIf

	; Is the target database prepared (Ortems objects created)?
	$rs = _SqlQuery("SELECT COUNT(*) FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id WHERE s.name = " & _SqlQuote($sSchema))
	If Not @error And IsObj($rs) And Not $rs.EOF Then
		Local $iTables = Int($rs.Fields(0).Value)
		If $iTables = 0 Then
			_Warn("The target database has NO tables in schema [" & $sSchema & "]. Create the Ortems objects first (Ortems Environment Manager).")
			_Led($ledSql, 2)
		Else
			_Log("Target schema [" & $sSchema & "] contains " & $iTables & " tables.")
		EndIf
	EndIf
	_Status("Status: SQL Server connection OK.")
EndFunc   ;==>_TestSqlServer

Func _Cleanup()
	_CloseLog()
	_CloseFirebird()
	_CloseSqlServer()
EndFunc   ;==>_Cleanup

Func _splash($Mode = "on")
	If $Mode = "on" Then
		$splashWin_X = 640
		$splashWin_Y = 360
		If $WinPos_X = -1 And $WinPos_Y = -1 Then
			Global $Form_Splash = GUICreate("", $splashWin_X, $splashWin_Y, -1, -1, $WS_POPUP, BitOR($WS_EX_TOPMOST, $WS_EX_TOOLWINDOW, $WS_EX_LAYERED))
		Else
			Global $Form_Splash = GUICreate("", $splashWin_X, $splashWin_Y, $WinPos_X, $WinPos_Y, $WS_POPUP, BitOR($WS_EX_TOPMOST, $WS_EX_TOOLWINDOW, $WS_EX_LAYERED))
		EndIf
		Global $Pic_Splash = GUICtrlCreatePic($sSplashPath, 5, 5, 630, 350)
		Global $percentage_BKColor = "0xC0C0C0"
		Global $Progress_Splash = GUICtrlCreateProgress(104, 288, 430, 17)
		Global $Label_Percentage = GUICtrlCreateLabel("0%", 540, 290, 100, -1, $SS_SIMPLE)
		GUICtrlSetColor($Label_Percentage, 0xFFFFFF)
		GUICtrlSetBkColor($Label_Percentage, $percentage_BKColor)
		Global $Label_version = GUICtrlCreateLabel(FileGetVersion(@ScriptFullPath), 560, 330, -1, -1, $SS_SIMPLE)
		GUICtrlSetColor($Label_version, 0xFFFFFF)
		GUICtrlSetBkColor($Label_version, $percentage_BKColor)
		GUISetState(@SW_SHOW, $Form_Splash)
		Return
	Else
		If $Mode = "off" Then
			GUIDelete($Form_Splash)
			GUISetState(@SW_SHOW, $hGUI)
			Return
		EndIf
	EndIf
EndFunc   ;==>_splash

; ===========================================================================
; Metadata (Firebird + SQL Server) with caches
; ===========================================================================
Func _SqlQuote($sVal)
	Return "'" & StringReplace(String($sVal), "'", "''") & "'"
EndFunc   ;==>_SqlQuote

Func _SqlIdent($sName)
	Return "[" & StringReplace(String($sName), "]", "]]") & "]"
EndFunc   ;==>_SqlIdent

Func _NormalizeTableName($sTable)
	Return StringUpper(StringStripWS(String($sTable), 3))
EndFunc   ;==>_NormalizeTableName

Func _DictSet(ByRef $d, $key, $value)
	If $d.Exists($key) Then $d.Remove($key)
	$d.Add($key, $value)
EndFunc   ;==>_DictSet

Func _ListFirebirdTables()
	Local $rs = _FbQuery("SELECT TRIM(rdb$relation_name) FROM rdb$relations WHERE rdb$system_flag = 0 AND rdb$view_blr IS NULL ORDER BY 1", "list tables")
	If @error Or Not IsObj($rs) Then Return SetError(1, 0, 0)
	Local $a[0]
	While Not $rs.EOF
		_Append1D($a, String($rs.Fields(0).Value))
		$rs.MoveNext()
	WEnd
	Return $a
EndFunc   ;==>_ListFirebirdTables

Func _FirebirdTableExists($sTable)
	If Not IsObj($g_dFbTables) Then
		$g_dFbTables = ObjCreate("Scripting.Dictionary")
		Local $a = _ListFirebirdTables()
		Local $i
		If Not @error Then
			For $i = 0 To UBound($a) - 1
				If Not $g_dFbTables.Exists(StringUpper($a[$i])) Then $g_dFbTables.Add(StringUpper($a[$i]), $a[$i])
			Next
		EndIf
	EndIf
	Return $g_dFbTables.Exists(_NormalizeTableName($sTable))
EndFunc   ;==>_FirebirdTableExists

Func _FirebirdColumnList($sTable)
	If Not IsObj($g_dFbColCache) Then $g_dFbColCache = ObjCreate("Scripting.Dictionary")
	Local $k = _NormalizeTableName($sTable)
	If $g_dFbColCache.Exists($k) Then Return $g_dFbColCache.Item($k)
	Local $s = "|"
	Local $rs = _FbQuery("SELECT TRIM(rdb$field_name) FROM rdb$relation_fields WHERE rdb$relation_name = '" & StringReplace($k, "'", "''") & "'", "columns")
	If Not @error And IsObj($rs) Then
		While Not $rs.EOF
			$s &= StringUpper(String($rs.Fields(0).Value)) & "|"
			$rs.MoveNext()
		WEnd
	EndIf
	$g_dFbColCache.Add($k, $s)
	Return $s
EndFunc   ;==>_FirebirdColumnList

Func _FirebirdColumnExists($sTable, $sColumn)
	Return (StringInStr(_FirebirdColumnList($sTable), "|" & StringUpper($sColumn) & "|") > 0)
EndFunc   ;==>_FirebirdColumnExists

Func _FindFirebirdColumn($sTable, ByRef $aCandidates)
	Local $i
	For $i = 0 To UBound($aCandidates) - 1
		If _FirebirdColumnExists($sTable, $aCandidates[$i]) Then Return $aCandidates[$i]
	Next
	Return ""
EndFunc   ;==>_FindFirebirdColumn

Func _GetFirebirdRowCount($sTable)
	Local $rs = _FbQuery("SELECT COUNT(*) FROM " & $sTable, "row count " & $sTable)
	If @error Or Not IsObj($rs) Then Return -1
	If $rs.EOF Then Return -1
	Local $v = $rs.Fields(0).Value
	If _IsNull($v) Then Return -1
	Return Int($v)
EndFunc   ;==>_GetFirebirdRowCount

Func _LoadTargetTables($sSchema)
	$g_dTgtTables = ObjCreate("Scripting.Dictionary")
	Local $rs = _SqlQuery("SELECT t.name FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id WHERE s.name = " & _SqlQuote($sSchema))
	If @error Or Not IsObj($rs) Then Return False
	Local $sName
	While Not $rs.EOF
		$sName = String($rs.Fields(0).Value)
		If Not $g_dTgtTables.Exists(StringUpper($sName)) Then $g_dTgtTables.Add(StringUpper($sName), $sName)
		$rs.MoveNext()
	WEnd
	Return True
EndFunc   ;==>_LoadTargetTables

Func _TargetTableExists($sSchema, $sTable)
	If Not IsObj($g_dTgtTables) Then _LoadTargetTables($sSchema)
	If Not IsObj($g_dTgtTables) Then Return False
	Return $g_dTgtTables.Exists(_NormalizeTableName($sTable))
EndFunc   ;==>_TargetTableExists

Func _TgtName($sSchema, $sTable)
	If _TargetTableExists($sSchema, $sTable) Then Return $g_dTgtTables.Item(_NormalizeTableName($sTable))
	Return $sTable
EndFunc   ;==>_TgtName

Func _TargetColumnList($sSchema, $sTable)
	Local $s = "|"
	Local $rs = _SqlQuery("SELECT COLUMN_NAME FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = " & _SqlQuote($sSchema) & " AND TABLE_NAME = " & _SqlQuote($sTable))
	If @error Or Not IsObj($rs) Then Return $s
	While Not $rs.EOF
		$s &= StringUpper(String($rs.Fields(0).Value)) & "|"
		$rs.MoveNext()
	WEnd
	Return $s
EndFunc   ;==>_TargetColumnList

Func _FindTargetColumn($sSchema, $sTable, ByRef $aCandidates)
	Local $sList = _TargetColumnList($sSchema, $sTable)
	Local $i
	For $i = 0 To UBound($aCandidates) - 1
		If StringInStr($sList, "|" & StringUpper($aCandidates[$i]) & "|") Then Return $aCandidates[$i]
	Next
	Return ""
EndFunc   ;==>_FindTargetColumn

Func _TypeCat($t)
	Switch $t
		Case "char", "varchar", "nchar", "nvarchar", "text", "ntext", "xml", "uniqueidentifier", "sysname"
			Return "T"
		Case "tinyint", "smallint", "int", "bigint", "decimal", "numeric", "real", "float", "money", "smallmoney"
			Return "N"
		Case "bit"
			Return "X"
		Case "date", "datetime", "datetime2", "smalldatetime", "time", "datetimeoffset"
			Return "D"
		Case "binary", "varbinary", "image"
			Return "B"
		Case "timestamp"
			Return "S"
	EndSwitch
	Return "T"
EndFunc   ;==>_TypeCat

; Returns [n][8]: 0 name, 1 type, 2 nullable, 3 hasDefault, 4 isPK, 5 isIdentity, 6 isComputed, 7 category
Func _GetTargetMeta($sSchema, $sTable)
	Local $sSql = "SELECT c.name, ty.name, c.is_nullable, CASE WHEN c.default_object_id <> 0 THEN 1 ELSE 0 END, c.is_identity, c.is_computed, " & _
			"CASE WHEN EXISTS (SELECT 1 FROM sys.indexes i JOIN sys.index_columns ic ON ic.object_id = i.object_id AND ic.index_id = i.index_id " & _
			"WHERE i.object_id = c.object_id AND i.is_primary_key = 1 AND ic.column_id = c.column_id) THEN 1 ELSE 0 END " & _
			"FROM sys.columns c JOIN sys.types ty ON ty.user_type_id = c.system_type_id " & _
			"WHERE c.object_id = OBJECT_ID(N" & _SqlQuote("[" & $sSchema & "].[" & $sTable & "]") & ") ORDER BY c.column_id"
	Local $rs = _SqlQuery($sSql)
	If @error Or Not IsObj($rs) Then Return SetError(1, 0, 0)
	Local $a[0][8]
	Local $r, $sType
	While Not $rs.EOF
		$r = UBound($a)
		ReDim $a[$r + 1][8]
		$sType = StringLower(String($rs.Fields(1).Value))
		$a[$r][0] = String($rs.Fields(0).Value)
		$a[$r][1] = $sType
		$a[$r][2] = (Int($rs.Fields(2).Value) <> 0)
		$a[$r][3] = (Int($rs.Fields(3).Value) = 1)
		$a[$r][4] = (Int($rs.Fields(6).Value) = 1)
		$a[$r][5] = (Int($rs.Fields(4).Value) <> 0)
		$a[$r][6] = (Int($rs.Fields(5).Value) <> 0)
		$a[$r][7] = _TypeCat($sType)
		$rs.MoveNext()
	WEnd
	If UBound($a) = 0 Then Return SetError(1, 0, 0)
	Return $a
EndFunc   ;==>_GetTargetMeta

; ===========================================================================
; Table ordering and dependency expansion
; ===========================================================================
Func _OrderTablesByForeignKeys(ByRef $aTables, $sSchema)
	Local $n = UBound($aTables)
	If $n = 0 Then Return $aTables
	Local $dDep = ObjCreate("Scripting.Dictionary")
	Local $dKids = ObjCreate("Scripting.Dictionary")
	Local $dDone = ObjCreate("Scripting.Dictionary")
	Local $i, $j, $k, $sChild, $sParent
	For $i = 0 To $n - 1
		$k = StringUpper($aTables[$i])
		If Not $dDep.Exists($k) Then
			$dDep.Add($k, 0)
			$dKids.Add($k, "|")
		EndIf
	Next

	Local $rs = _SqlQuery("SELECT child.name, parent.name FROM sys.foreign_keys fk " & _
			"JOIN sys.tables child ON fk.parent_object_id = child.object_id JOIN sys.schemas cs ON child.schema_id = cs.schema_id " & _
			"JOIN sys.tables parent ON fk.referenced_object_id = parent.object_id JOIN sys.schemas ps ON parent.schema_id = ps.schema_id " & _
			"WHERE cs.name = " & _SqlQuote($sSchema) & " AND ps.name = " & _SqlQuote($sSchema))
	If @error Or Not IsObj($rs) Then
		_Warn("Could not read SQL Server foreign keys. Keeping the selected table order.")
		Return $aTables
	EndIf
	While Not $rs.EOF
		$sChild = StringUpper(String($rs.Fields(0).Value))
		$sParent = StringUpper(String($rs.Fields(1).Value))
		If $sChild <> $sParent And $dDep.Exists($sChild) And $dDep.Exists($sParent) Then
			_DictSet($dDep, $sChild, Int($dDep.Item($sChild)) + 1)
			_DictSet($dKids, $sParent, String($dKids.Item($sParent)) & $sChild & "|")
		EndIf
		$rs.MoveNext()
	WEnd

	Local $aOut[0]
	Local $bProgress, $aKid
	While UBound($aOut) < $n
		$bProgress = False
		For $i = 0 To $n - 1
			$k = StringUpper($aTables[$i])
			If $dDone.Exists($k) Then ContinueLoop
			If Int($dDep.Item($k)) <> 0 Then ContinueLoop
			_Append1D($aOut, $aTables[$i])
			$dDone.Add($k, True)
			$bProgress = True
			$aKid = StringSplit(String($dKids.Item($k)), "|", 2)
			For $j = 0 To UBound($aKid) - 1
				If $aKid[$j] = "" Then ContinueLoop
				If $dDep.Exists($aKid[$j]) Then _DictSet($dDep, $aKid[$j], Int($dDep.Item($aKid[$j])) - 1)
			Next
		Next
		If Not $bProgress Then
			_Warn("Circular or unresolved FK dependency detected. Remaining tables keep the selected order.")
			For $i = 0 To $n - 1
				$k = StringUpper($aTables[$i])
				If Not $dDone.Exists($k) Then
					_Append1D($aOut, $aTables[$i])
					$dDone.Add($k, True)
				EndIf
			Next
		EndIf
	WEnd
	_Log("Table order adjusted using SQL Server foreign keys (parents first).")
	Return $aOut
EndFunc   ;==>_OrderTablesByForeignKeys

Func _GetOrtemsSemanticRank($sTable)
	Local $t = _NormalizeTableName($sTable)
	Switch $t
		Case "ENCOURS"
			Return 10
		Case "VERSION", "SYS_LOCK", "SYS_TRACEUSER", "USER_TRACE", "REPORT_TYPES", "REPORTS", "REPORT_PARAMS", "REPORT_QUERIES", "REPORTS_TEMPLATES"
			Return 12
		Case "BUSINESS_CONFIG"
			Return 15
		Case "B_GAMM", "B_BIBL_GAMM", "B_MACRO_GAMM"
			Return 40
		Case "B_PHAS", "B_PHMA", "B_PHM"
			Return 45
		Case "B_PREC", "B_PREC_ETAP", "B_PREN", "B_PREN2"
			Return 48
		Case "E_OF", "E_OF_TYPV", "E_OF_VER", "E_OF_E_OF", "OF_TYPV"
			Return 60
		Case "E_OF2", "E_OF_TYPV2", "E_OF_VER2", "E_OF_E_OF2"
			Return 61
		Case "B_BT"
			Return 70
		Case "B_BT2"
			Return 71
		Case "BT_ART", "BT_PARM", "BT_PARMC", "BT_LIMI", "BT_QUAL", "BT_QUAL_RS", "BT_SER", "BT_BT"
			Return 80
		Case "BT_ART2", "BT_PARM2", "BT_PARMC2", "BT_LIMI2", "BT_QUAL2", "BT_QUAL_RS2", "BT_SER2", "BT_BT2"
			Return 81
		Case "E_COP", "E_CPP", "E_OPERAT", "E_RSV_RES", "E_REG", "E_SER", "E_NOME", "E_ALIM_STOC", "E_WO_DEPENDENCY", "B_WO_DEPENDENCY"
			Return 90
		Case "E_COP2", "E_CPP2", "E_OPERAT2", "E_RSV_RES2", "E_REG2", "E_SER2", "E_NOME2", "E_ALIM_STOC2", "E_WO_DEPENDENCY2"
			Return 91
	EndSwitch
	If StringLeft($t, 2) = "B_" Or StringLeft($t, 2) = "P_" Or StringLeft($t, 2) = "I_" Then Return 30
	If StringLeft($t, 4) = "BT_" Then Return 85
	If StringLeft($t, 2) = "E_" Then Return 95
	Return 50
EndFunc   ;==>_GetOrtemsSemanticRank

; Stable ordering by semantic rank (insertion sort keeps the user's order inside a rank).
Func _ApplyOrtemsSemanticOrder(ByRef $aTables)
	Local $n = UBound($aTables)
	If $n = 0 Then Return $aTables
	Local $aOut[$n]
	Local $aRank[$n]
	Local $i, $j, $tmp, $iTmp
	For $i = 0 To $n - 1
		$aOut[$i] = $aTables[$i]
		$aRank[$i] = _GetOrtemsSemanticRank($aTables[$i])
	Next
	For $i = 1 To $n - 1
		$tmp = $aOut[$i]
		$iTmp = $aRank[$i]
		$j = $i - 1
		While $j >= 0 And $aRank[$j] > $iTmp
			$aOut[$j + 1] = $aOut[$j]
			$aRank[$j + 1] = $aRank[$j]
			$j -= 1
		WEnd
		$aOut[$j + 1] = $tmp
		$aRank[$j + 1] = $iTmp
	Next
	_Log("Table order adjusted using Ortems semantic dependencies (routings > WO headers > WO phases > details).")
	Return $aOut
EndFunc   ;==>_ApplyOrtemsSemanticOrder

Func _EnsureTableSelectedIfAvailable(ByRef $aTables, $sSchema, $sTable, $sReason)
	If _ArrayHasTable($aTables, $sTable) Then Return True
	If Not _FirebirdTableExists($sTable) Then
		_Warn("Ortems dependency: source table " & $sTable & " is expected but does not exist in Firebird (" & $sReason & ").")
		Return False
	EndIf
	If Not _TargetTableExists($sSchema, $sTable) Then
		_Warn("Ortems dependency: target table " & $sTable & " is expected but does not exist in SQL Server (" & $sReason & ").")
		Return False
	EndIf
	_Append1D($aTables, $sTable)
	_MarkTableChecked($sTable)
	_Log("Dependency: auto-selected table " & $sTable & " (" & $sReason & ").")
	Return True
EndFunc   ;==>_EnsureTableSelectedIfAvailable

Func _ExpandOrtemsRequiredTables(ByRef $aTables, $sSchema)
	If _ArrayHasAnyTable($aTables, "B_PHAS|B_PREC|B_PREC_ETAP|B_PHM|B_PHMA") Then _EnsureTableSelectedIfAvailable($aTables, $sSchema, "B_GAMM", "routing header required by phases/precedences")
	If _ArrayHasAnyTable($aTables, "B_PREC|B_PREC_ETAP") Then _EnsureTableSelectedIfAvailable($aTables, $sSchema, "B_PHAS", "required by routing precedences")
	If _ArrayHasAnyTable($aTables, "E_OF|E_OF_VER|E_OF_TYPV|E_OF_E_OF|OF_TYPV|B_BT|BT_ART|BT_PARM|BT_PARMC|BT_LIMI|BT_QUAL|BT_QUAL_RS|BT_SER|BT_BT|E_COP|E_CPP|E_OPERAT|E_RSV_RES|E_REG|E_SER|E_NOME|E_ALIM_STOC|E_WO_DEPENDENCY") Then
		_EnsureTableSelectedIfAvailable($aTables, $sSchema, "E_OF", "current WO header")
		_EnsureTableSelectedIfAvailable($aTables, $sSchema, "B_BT", "current WO phases")
	EndIf
	If _ArrayHasAnyTable($aTables, "E_OF2|E_OF_VER2|E_OF_TYPV2|E_OF_E_OF2|B_BT2|BT_ART2|BT_PARM2|BT_PARMC2|BT_LIMI2|BT_QUAL2|BT_QUAL_RS2|BT_SER2|BT_BT2|E_COP2|E_CPP2|E_OPERAT2|E_RSV_RES2|E_REG2|E_SER2|E_NOME2|E_ALIM_STOC2|E_WO_DEPENDENCY2") Then
		_EnsureTableSelectedIfAvailable($aTables, $sSchema, "E_OF2", "scenario WO header")
		_EnsureTableSelectedIfAvailable($aTables, $sSchema, "B_BT2", "scenario WO phases")
	EndIf
EndFunc   ;==>_ExpandOrtemsRequiredTables

; If a child table is selected, its SQL Server FK parents are imported as well (repeated up to 25 levels).
Func _ExpandSqlForeignKeyParentTables(ByRef $aTables, $sSchema)
	Local $rs = _SqlQuery("SELECT DISTINCT child.name, parent.name FROM sys.foreign_keys fk " & _
			"JOIN sys.tables child ON fk.parent_object_id = child.object_id JOIN sys.schemas cs ON child.schema_id = cs.schema_id " & _
			"JOIN sys.tables parent ON fk.referenced_object_id = parent.object_id JOIN sys.schemas ps ON parent.schema_id = ps.schema_id " & _
			"WHERE cs.name = " & _SqlQuote($sSchema) & " AND ps.name = " & _SqlQuote($sSchema))
	If @error Or Not IsObj($rs) Then
		_Warn("FK dependency check: could not read target foreign keys. Continuing with the selected tables only.")
		Return
	EndIf
	Local $sPairs = ""
	Local $sC, $sP
	While Not $rs.EOF
		$sC = String($rs.Fields(0).Value)
		$sP = String($rs.Fields(1).Value)
		If StringUpper($sC) <> StringUpper($sP) Then $sPairs &= $sC & Chr(30) & $sP & Chr(31)
		$rs.MoveNext()
	WEnd
	If $sPairs = "" Then Return
	Local $aPairs = StringSplit($sPairs, Chr(31), 2)
	Local $aOne
	Local $iPass = 0, $iAdded = 0, $i
	Local $bAdded = True
	While $bAdded And $iPass < 25
		$bAdded = False
		$iPass += 1
		For $i = 0 To UBound($aPairs) - 1
			If $aPairs[$i] = "" Then ContinueLoop
			$aOne = StringSplit($aPairs[$i], Chr(30), 2)
			If UBound($aOne) < 2 Then ContinueLoop
			If _ArrayHasTable($aTables, $aOne[0]) And Not _ArrayHasTable($aTables, $aOne[1]) Then
				If _EnsureTableSelectedIfAvailable($aTables, $sSchema, $aOne[1], "FK parent of " & $aOne[0]) Then
					$iAdded += 1
					$bAdded = True
				EndIf
			EndIf
		Next
	WEnd
	If $iAdded > 0 Then _Warn("Added " & $iAdded & " FK parent table(s) required by the selected child tables.")
EndFunc   ;==>_ExpandSqlForeignKeyParentTables

; ===========================================================================
; Clear / triggers / constraints / backup / FK validation
; ===========================================================================
Func _SetTableTriggers($sSchema, $sTable, $bEnable)
	If Not _TargetTableExists($sSchema, $sTable) Then Return True
	Local $sAction = _IIf($bEnable, "ENABLE", "DISABLE")
	_SqlExec($sAction & " TRIGGER ALL ON " & _SqlIdent($sSchema) & "." & _SqlIdent($sTable) & ";", False, False)
	If $g_bLastSqlExecFailed Then
		_Warn("Could not " & StringLower($sAction) & " triggers on [" & $sSchema & "].[" & $sTable & "]." & _IIf($bEnable, " Check this table manually in SQL Server.", ""))
		Return False
	EndIf
	Return True
EndFunc   ;==>_SetTableTriggers

Func _SetTriggersForTables(ByRef $aTables, $sSchema, $bEnable)
	_Log(_IIf($bEnable, "Re-enabling", "Disabling") & " target table triggers...")
	Local $bAllOk = True
	Local $i
	For $i = 0 To UBound($aTables) - 1
		If Mod($i, 20) = 0 Then _PumpGui()
		If Not _SetTableTriggers($sSchema, $aTables[$i], $bEnable) Then $bAllOk = False
	Next
	Return $bAllOk
EndFunc   ;==>_SetTriggersForTables

Func _SetTableConstraints($sSchema, $sTable, $bEnable)
	If Not _TargetTableExists($sSchema, $sTable) Then Return True
	Local $sAction = _IIf($bEnable, "CHECK CONSTRAINT ALL", "NOCHECK CONSTRAINT ALL")
	_SqlExec("ALTER TABLE " & _SqlIdent($sSchema) & "." & _SqlIdent($sTable) & " " & $sAction & ";", False, False)
	If $g_bLastSqlExecFailed Then
		_Warn("Could not " & _IIf($bEnable, "re-enable", "disable") & " constraints on [" & $sSchema & "].[" & $sTable & "].")
		Return False
	EndIf
	Return True
EndFunc   ;==>_SetTableConstraints

Func _SetConstraintsForTables(ByRef $aTables, $sSchema, $bEnable)
	_Log(_IIf($bEnable, "Re-enabling", "Disabling") & " SQL Server constraints on the selected tables...")
	Local $bAllOk = True
	Local $i
	For $i = 0 To UBound($aTables) - 1
		If Mod($i, 20) = 0 Then _PumpGui()
		If Not _SetTableConstraints($sSchema, $aTables[$i], $bEnable) Then $bAllOk = False
	Next
	Return $bAllOk
EndFunc   ;==>_SetConstraintsForTables

Func _ClearSelectedTables(ByRef $aOrdered, $sSchema)
	_Log("Clear before load is ON. Purging the selected tables (children first).")
	Local $bAllOk = True
	Local $i, $sTable, $sFull
	If Not _SetConstraintsForTables($aOrdered, $sSchema, False) Then $bAllOk = False
	If Not _SetTriggersForTables($aOrdered, $sSchema, False) Then $bAllOk = False

	For $i = UBound($aOrdered) - 1 To 0 Step -1
		_PumpGui()
		If $g_bAbort Then
			$bAllOk = False
			ExitLoop
		EndIf
		$sTable = $aOrdered[$i]
		If Not _TargetTableExists($sSchema, $sTable) Then ContinueLoop
		$sFull = _SqlIdent($sSchema) & "." & _SqlIdent($sTable)
		_Status("Status: Clearing " & $sTable & "...")
		_SetTableStatus($sTable, "Clearing...")
		_SqlExec("DELETE FROM " & $sFull & ";", True, True)
		If $g_bLastSqlExecFailed Then
			_Log("ERROR: Failed to clear " & $sFull)
			$bAllOk = False
		EndIf
	Next

	If Not _SetTriggersForTables($aOrdered, $sSchema, True) Then $bAllOk = False
	If Not _SetConstraintsForTables($aOrdered, $sSchema, True) Then $bAllOk = False
	Return $bAllOk
EndFunc   ;==>_ClearSelectedTables

; Backup uses SQL Server's default backup folder (path is on the SERVER).
Func _BackupTarget()
	Local $sDb = StringStripWS(GUICtrlRead($cmbDb), 3)
	_Status("Status: Backing up database " & $sDb & "...")
	_Log("Backing up database [" & $sDb & "] (COPY_ONLY)...")
	Local $rs = _SqlQuery("SELECT CAST(SERVERPROPERTY('InstanceDefaultBackupPath') AS NVARCHAR(500))")
	If @error Or Not IsObj($rs) Or $rs.EOF Then Return False
	Local $sDir = String($rs.Fields(0).Value)
	If _IsNull($rs.Fields(0).Value) Or $sDir = "" Then
		_Warn("Could not determine the SQL Server default backup folder.")
		Return False
	EndIf
	If StringRight($sDir, 1) <> "\" Then $sDir &= "\"
	Local $sFile = $sDir & "Importer_" & $sDb & "_" & _FileStamp() & ".bak"

	$g_bComError = False
	If IsObj($g_oSqlConn) Then $g_oSqlConn.Errors.Clear()
	$g_bInSqlExec = True
	$g_oSqlConn.Execute("BACKUP DATABASE " & _SqlIdent($sDb) & " TO DISK = N" & _SqlQuote($sFile) & " WITH COPY_ONLY, INIT, STATS = 100")
	Local $iErr = @error
	$g_bInSqlExec = False
	If $iErr Or $g_bComError Or _AdoHasRealError($g_oSqlConn) Then
		_CollectAdoErrors($g_oSqlConn)
		_Warn("Backup failed: " & StringStripWS(StringReplace($g_sLastAdoErrorText, @CRLF, " "), 7))
		Return False
	EndIf
	If IsObj($g_oSqlConn) Then $g_oSqlConn.Errors.Clear()
	_Log("Backup created on the SQL Server machine: " & $sFile)
	Return True
EndFunc   ;==>_BackupTarget

Func _ValidateForeignKeys(ByRef $aTables, $sSchema)
	_Log("Validating foreign keys on the loaded tables (DBCC CHECKCONSTRAINTS)...")
	Local $iBad = 0
	Local $i, $rs, $iRows, $sTable
	For $i = 0 To UBound($aTables) - 1
		_PumpGui()
		If $g_bAbort Then ExitLoop
		$sTable = $aTables[$i]
		If Not _TargetTableExists($sSchema, $sTable) Then ContinueLoop
		_ProgressUpdate()
		$rs = _SqlQuery("DBCC CHECKCONSTRAINTS (N" & _SqlQuote(_SqlIdent($sSchema) & "." & _SqlIdent($sTable)) & ") WITH NO_INFOMSGS")
		If @error Or Not IsObj($rs) Then ContinueLoop
		If $rs.State <> 1 Then ContinueLoop
		$iRows = 0
		While Not $rs.EOF
			$iRows += 1
			If $iRows <= 3 Then _Warn("FK violation in " & $sTable & " | Constraint: " & String($rs.Fields(1).Value) & " | Row: " & _Shorten(String($rs.Fields(2).Value), 200))
			$rs.MoveNext()
		WEnd
		If $iRows > 0 Then
			$iBad += $iRows
			_Warn(_Num($iRows) & " foreign key violation(s) in " & $sTable & ".")
		EndIf
	Next
	If $iBad = 0 Then
		_Log("Foreign key validation passed: no violations found.")
	Else
		_Warn("Foreign key validation found " & _Num($iBad) & " violating row(s). Review the log before opening Ortems.")
	EndIf
	Return ($iBad = 0)
EndFunc   ;==>_ValidateForeignKeys

; ===========================================================================
; SQL literal engine (no GUI reads, categories precomputed from target metadata)
; ===========================================================================
Func _SqlTextLiteral($sVal)
	Return "N'" & StringReplace(String($sVal), "'", "''") & "'"
EndFunc   ;==>_SqlTextLiteral

Func _BinaryToTextSafe($v)
	If VarGetType($v) = "Binary" Then
		Local $s = BinaryToString($v, 1)
		If @error Then $s = BinaryToString($v, 4)
		Return $s
	EndIf
	Return String($v)
EndFunc   ;==>_BinaryToTextSafe

Func _BytesArrayToHex(ByRef $a)
	Local $hex = ""
	Local $i
	For $i = 0 To UBound($a) - 1
		If IsNumber($a[$i]) Then $hex &= Hex(Int($a[$i]), 2)
	Next
	Return $hex
EndFunc   ;==>_BytesArrayToHex

Func _SqlBinaryLiteral($v)
	If VarGetType($v) = "Binary" Then Return "0x" & Hex($v)
	If IsArray($v) Then
		Local $hex = _BytesArrayToHex($v)
		If $hex <> "" Then Return "0x" & $hex
	EndIf
	If IsObj($v) Then Return "0x"
	Local $b = Binary($v)
	If @error = 0 And VarGetType($b) = "Binary" Then Return "0x" & Hex($b)
	Return "0x"
EndFunc   ;==>_SqlBinaryLiteral

; Returns "YYYY-MM-DD HH:MM:SS[.fff]" or "" when the value cannot be understood.
Func _ToIsoDateTime($v)
	Local $s = StringStripWS(String($v), 3)
	If $s = "" Then Return ""
	Local $m = StringRegExp($s, "^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:[ T](\d{1,2}):(\d{2})(?::(\d{2})(\.\d+)?)?)?", 1)
	Local $h = 0, $n = 0, $sec = 0, $frac = ""
	If IsArray($m) Then
		If UBound($m) > 3 Then $h = Int($m[3])
		If UBound($m) > 4 Then $n = Int($m[4])
		If UBound($m) > 5 Then $sec = Int($m[5])
		If UBound($m) > 6 Then $frac = StringLeft($m[6], 4)
		Return StringFormat("%04d-%02d-%02d %02d:%02d:%02d", Int($m[0]), Int($m[1]), Int($m[2]), $h, $n, $sec) & $frac
	EndIf

	; Compact numeric formats: YYYYMMDD[HHMM[SS]]
	$m = StringRegExp($s, "^(\d{4})(\d{2})(\d{2})(?:(\d{2})(\d{2})(\d{2})?)?$", 1)
	If IsArray($m) Then
		If UBound($m) > 3 Then $h = Int($m[3])
		If UBound($m) > 4 Then $n = Int($m[4])
		If UBound($m) > 5 Then $sec = Int($m[5])
		Return StringFormat("%04d-%02d-%02d %02d:%02d:%02d", Int($m[0]), Int($m[1]), Int($m[2]), $h, $n, $sec)
	EndIf

	; d/m/yyyy or m/d/yyyy or d.m.yyyy [hh:mm[:ss]]
	$m = StringRegExp($s, "^(\d{1,2})([/.])(\d{1,2})[/.](\d{4})(.*)$", 1)
	If IsArray($m) Then
		Local $p1 = Int($m[0]), $p2 = Int($m[2]), $iY = Int($m[3])
		Local $iD = $p1, $iM = $p2
		If $m[1] = "/" And $p1 <= 12 And $p2 > 12 Then
			$iM = $p1
			$iD = $p2
		EndIf
		Local $tm = StringRegExp(StringStripWS($m[4], 3), "(\d{1,2}):(\d{1,2})(?::(\d{1,2}))?", 1)
		If IsArray($tm) Then
			$h = Int($tm[0])
			$n = Int($tm[1])
			If UBound($tm) > 2 Then $sec = Int($tm[2])
		EndIf
		Return StringFormat("%04d-%02d-%02d %02d:%02d:%02d", $iY, $iM, $iD, $h, $n, $sec)
	EndIf
	Return ""
EndFunc   ;==>_ToIsoDateTime

Func _NullRep($cat, $bNullable, $bHasDef, $sType)
	If $bNullable Then Return "NULL"
	If Not $g_bFallbackNotNull Then Return "NULL"
	If $bHasDef Then Return "DEFAULT"
	Switch $cat
		Case "N", "X"
			Return "0"
		Case "D"
			If $sType = "time" Then Return "'00:00:00'"
			Return "'1900-01-01 00:00:00'"
		Case "B"
			Return "0x"
	EndSwitch
	Return "N''"
EndFunc   ;==>_NullRep

; Converts one Firebird value into a T-SQL literal using the TARGET column definition.
Func _Lit($v, $cat, $bNullable, $bHasDef, $sType)
	If _IsNull($v) Then Return _NullRep($cat, $bNullable, $bHasDef, $sType)
	Local $s
	If IsObj($v) Then
		If $cat = "T" Then Return _SqlTextLiteral(_BinaryToTextSafe($v))
		If $cat = "B" Then Return "0x"
		Return _NullRep($cat, $bNullable, $bHasDef, $sType)
	EndIf
	Switch $cat
		Case "T"
			If VarGetType($v) = "Binary" Then Return _SqlTextLiteral(_BinaryToTextSafe($v))
			$s = String($v)
			If $s = "" Or (StringLeft($s, 1) = " " And StringStripWS($s, 3) = "") Then
				If $g_bEmptyAsNull And $bNullable Then Return "NULL"
				If $g_bFallbackNotNull And Not $bNullable And $bHasDef Then Return "DEFAULT"
			EndIf
			Return "N'" & StringReplace($s, "'", "''") & "'"
		Case "N"
			$s = StringReplace(StringStripWS(String($v), 3), ",", ".")
			If $s = "" Then Return _NullRep($cat, $bNullable, $bHasDef, $sType)
			If Not StringRegExp($s, "^[-+]?(\d+\.?\d*|\.\d+)([eE][-+]?\d+)?$") Then Return _SqlTextLiteral($s)
			Return $s
		Case "D"
			$s = _ToIsoDateTime($v)
			If $s = "" Then Return _NullRep($cat, $bNullable, $bHasDef, $sType)
			Return "'" & $s & "'"
		Case "X"
			$s = StringLower(StringStripWS(String($v), 3))
			If $s = "" Then Return _NullRep($cat, $bNullable, $bHasDef, $sType)
			If $s = "true" Then Return "1"
			If $s = "false" Then Return "0"
			Return String(Int($s))
		Case "B"
			Return _SqlBinaryLiteral($v)
	EndSwitch
	Return _SqlTextLiteral(String($v))
EndFunc   ;==>_Lit

Func _RowLiteral(ByRef $aData, $r, ByRef $aCols, $c, $sTU, $bLog)
	If $aCols[$c][8] Then
		Local $sEff = ""
		If $aCols[$c][6] >= 0 Then
			Local $vEff = $aData[$aCols[$c][6]][$r]
			If Not _IsNull($vEff) And Not IsObj($vEff) Then $sEff = _ToIsoDateTime($vEff)
		EndIf
		If $sEff <> "" Then Return "'" & $sEff & "'"
		Return _OrtemsEffLiteral($sTU, $aData, $r, $aCols, $aCols[$c][0], $bLog)
	EndIf
	Local $v = ""
	If $aCols[$c][6] >= 0 Then $v = $aData[$aCols[$c][6]][$r]
	Return _Lit($v, $aCols[$c][7], $aCols[$c][2], $aCols[$c][3], $aCols[$c][1])
EndFunc   ;==>_RowLiteral

Func _BuildTuple(ByRef $aData, $r, ByRef $aCols, $sTU)
	Local $s = "("
	Local $c
	For $c = 0 To UBound($aCols) - 1
		If $c > 0 Then $s &= ","
		$s &= _RowLiteral($aData, $r, $aCols, $c, $sTU, True)
	Next
	Return $s & ")"
EndFunc   ;==>_BuildTuple

Func _BuildPkWhere(ByRef $aData, $r, ByRef $aCols, $sTU)
	Local $sW = ""
	Local $iPk = 0
	Local $c, $lit
	For $c = 0 To UBound($aCols) - 1
		If Not $aCols[$c][4] Then ContinueLoop
		$iPk += 1
		$lit = _RowLiteral($aData, $r, $aCols, $c, $sTU, False)
		If $lit = "DEFAULT" Then Return ""
		If $sW <> "" Then $sW &= " AND "
		If $lit = "NULL" Then
			$sW &= _SqlIdent($aCols[$c][0]) & " IS NULL"
		Else
			$sW &= _SqlIdent($aCols[$c][0]) & " = " & $lit
		EndIf
	Next
	If $iPk = 0 Then Return ""
	Return $sW
EndFunc   ;==>_BuildPkWhere

Func _RowExistsByPk($sFull, $sWhere)
	Local $rs = _SqlQuery("SELECT TOP 1 1 FROM " & $sFull & " WHERE " & $sWhere)
	If @error Or Not IsObj($rs) Then Return False
	If $rs.EOF Then Return False
	Return True
EndFunc   ;==>_RowExistsByPk

Func _RowSnapshot(ByRef $aData, $r, ByRef $aCols, $iMax)
	Local $s = ""
	Local $c, $v, $sVal
	For $c = 0 To UBound($aCols) - 1
		$sVal = "<n/a>"
		If $aCols[$c][6] >= 0 Then
			$v = $aData[$aCols[$c][6]][$r]
			If _IsNull($v) Then
				$sVal = "<NULL>"
			ElseIf IsObj($v) Then
				$sVal = "<BLOB>"
			ElseIf VarGetType($v) = "Binary" Then
				$sVal = "<BINARY>"
			Else
				$sVal = _Shorten(String($v), 80)
			EndIf
		EndIf
		If $s <> "" Then $s &= " | "
		$s &= $aCols[$c][0] & "=" & $sVal
		If StringLen($s) >= $iMax Then ExitLoop
	Next
	Return _Shorten($s, $iMax)
EndFunc   ;==>_RowSnapshot

Func _RowSearchText(ByRef $aData, $r)
	Local $s = ""
	Local $f, $v
	For $f = 0 To UBound($aData, 1) - 1
		$v = $aData[$f][$r]
		If _IsNull($v) Or IsObj($v) Then ContinueLoop
		If VarGetType($v) = "Binary" Then
			$s &= "|" & StringUpper(_BinaryToTextSafe($v))
		Else
			$s &= "|" & StringUpper(String($v))
		EndIf
	Next
	Return $s
EndFunc   ;==>_RowSearchText

; ===========================================================================
; Row fetching
; ===========================================================================
Func _FetchBlockSlow($rs, $iRows, $nF)
	Local $a[$nF][$iRows]
	Local $r = 0
	Local $f
	While Not $rs.EOF And $r < $iRows
		For $f = 0 To $nF - 1
			$a[$f][$r] = $rs.Fields($f).Value
		Next
		$r += 1
		$rs.MoveNext()
	WEnd
	If $r = 0 Then Return SetError(1, 0, 0)
	If $r < $iRows Then ReDim $a[$nF][$r]
	Return $a
EndFunc   ;==>_FetchBlockSlow

Func _FetchBlock($rs, $iRows, $nF)
	Local $a = $rs.GetRows($iRows)
	If @error Or Not IsArray($a) Then Return _FetchBlockSlow($rs, $iRows, $nF)
	If UBound($a, 0) <> 2 Or UBound($a, 1) <> $nF Then Return _FetchBlockSlow($rs, $iRows, $nF)
	Return $a
EndFunc   ;==>_FetchBlock

; ===========================================================================
; Import one table
; ===========================================================================
Func _FindColIdx(ByRef $aCols, ByRef $aCand)
	Local $i, $c
	For $i = 0 To UBound($aCand) - 1
		For $c = 0 To UBound($aCols) - 1
			If $aCols[$c][6] >= 0 And StringUpper($aCols[$c][0]) = StringUpper($aCand[$i]) Then Return $c
		Next
	Next
	Return -1
EndFunc   ;==>_FindColIdx

; Cols: 0 name, 1 type, 2 nullable, 3 hasDefault, 4 isPK, 5 isIdentity, 6 sourceIndex (-1 = target only), 7 category, 8 effectivity flag
Func _BuildImportCols($rs, $sTable, $sSchema, ByRef $aMeta)
	Local $dT = ObjCreate("Scripting.Dictionary")
	Local $dSrc = ObjCreate("Scripting.Dictionary")
	Local $i, $m, $k, $r
	Local $sMissing = ""
	Local $sTU = _NormalizeTableName($sTable)
	Local $a[0][9]
	For $i = 0 To UBound($aMeta) - 1
		$dT.Add(StringUpper($aMeta[$i][0]), $i)
	Next
	For $i = 0 To $rs.Fields.Count - 1
		$k = StringUpper(String($rs.Fields($i).Name))
		$dSrc.Add($k, $i)
		If Not $dT.Exists($k) Then
			$sMissing &= " " & $k
			ContinueLoop
		EndIf
		$m = $dT.Item($k)
		If $aMeta[$m][6] Or $aMeta[$m][7] = "S" Then ContinueLoop
		$r = UBound($a)
		ReDim $a[$r + 1][9]
		$a[$r][0] = $aMeta[$m][0]
		$a[$r][1] = $aMeta[$m][1]
		$a[$r][2] = $aMeta[$m][2]
		$a[$r][3] = $aMeta[$m][3]
		$a[$r][4] = $aMeta[$m][4]
		$a[$r][5] = $aMeta[$m][5]
		$a[$r][6] = $i
		$a[$r][7] = $aMeta[$m][7]
		$a[$r][8] = ($g_bOrtemsSafe And ($sTU = "E_OF_VER" Or $sTU = "E_OF_VER2") And StringInStr($k, "VER_EFFET_DEBUT") > 0)
	Next
	If $sMissing <> "" Then _Warn("Table " & $sTable & ": source columns not found in target (skipped):" & _Shorten($sMissing, 300))

	; Ortems: mandatory target-only effectivity columns are resolved from the WO chain.
	If $g_bOrtemsSafe And ($sTU = "E_OF_VER" Or $sTU = "E_OF_VER2") Then
		Local $aEff[2] = ["VER_EFFET_DEBUT", "VER_EFFET_DEBUT2"]
		For $i = 0 To 1
			If $dT.Exists($aEff[$i]) And Not $dSrc.Exists($aEff[$i]) Then
				$m = $dT.Item($aEff[$i])
				$r = UBound($a)
				ReDim $a[$r + 1][9]
				$a[$r][0] = $aMeta[$m][0]
				$a[$r][1] = $aMeta[$m][1]
				$a[$r][2] = $aMeta[$m][2]
				$a[$r][3] = $aMeta[$m][3]
				$a[$r][4] = $aMeta[$m][4]
				$a[$r][5] = $aMeta[$m][5]
				$a[$r][6] = -1
				$a[$r][7] = $aMeta[$m][7]
				$a[$r][8] = True
				_Log("Ortems: target-only mandatory column added to " & $sTable & ": " & $aMeta[$m][0] & " (resolved from the WO chain).")
			EndIf
		Next
	EndIf

	; Warn about mandatory target columns that nobody fills.
	Local $sNeed = ""
	For $i = 0 To UBound($aMeta) - 1
		If $aMeta[$i][2] Or $aMeta[$i][3] Or $aMeta[$i][5] Or $aMeta[$i][6] Or $aMeta[$i][7] = "S" Then ContinueLoop
		If Not $dSrc.Exists(StringUpper($aMeta[$i][0])) Then $sNeed &= " " & $aMeta[$i][0]
	Next
	If $sNeed <> "" And Not $g_bFallbackNotNull Then _Warn("Table " & $sTable & ": NOT NULL target columns without default are not provided by the source:" & _Shorten($sNeed, 300))
	Return $a
EndFunc   ;==>_BuildImportCols

Func _SetIdentityInsert($sFull, $bOn)
	_SqlExec("SET IDENTITY_INSERT " & $sFull & " " & _IIf($bOn, "ON", "OFF") & ";", $bOn, $bOn)
	If $g_bLastSqlExecFailed Then
		If Not $bOn Then _Warn("Could not disable IDENTITY_INSERT on " & $sFull & ".")
		Return False
	EndIf
	Return True
EndFunc   ;==>_SetIdentityInsert

Func _ImportTable($sTable, $sSchema, $iSrcRows)
	$g_tRead = 0
	$g_tIns = 0
	$g_tDup = 0
	$g_tSkip = 0
	$g_tQuar = 0
	$g_tOrph = 0
	Local $sTU = _NormalizeTableName($sTable)

	If Not _TargetTableExists($sSchema, $sTable) Then
		_Warn("Target table does not exist. Skipping source table: [" & $sSchema & "].[" & $sTable & "]")
		$g_iSkippedTables += 1
		Return SetError(0, 1, True)
	EndIf
	If $g_bOrtemsSafe And $sTU = "B_DT" Then
		_Warn("Ortems safe mode: skipping table B_DT (copied WIP detail rows trigger PL_0445 when Ortems recalls WIP).")
		$g_iSkippedTables += 1
		Return SetError(0, 1, True)
	EndIf

	Local $sTgt = _TgtName($sSchema, $sTable)
	Local $aMeta = _GetTargetMeta($sSchema, $sTgt)
	If @error Then
		_Log("ERROR: Could not read target metadata for [" & $sSchema & "].[" & $sTgt & "].")
		Return False
	EndIf
	Local $rs = _FbQuery("SELECT * FROM " & $sTable, "table data " & $sTable)
	If @error Or Not IsObj($rs) Then
		_Log("ERROR: Failed to read data from Firebird table " & $sTable & ".")
		Return False
	EndIf
	Local $aCols = _BuildImportCols($rs, $sTable, $sSchema, $aMeta)
	If UBound($aCols) = 0 Then
		_Log("ERROR: No matching columns between source and target for table " & $sTable & ".")
		Return False
	EndIf

	Local $nF = $rs.Fields.Count
	Local $nC = UBound($aCols)
	Local $sFull = _SqlIdent($sSchema) & "." & _SqlIdent($sTgt)
	Local $sColList = ""
	Local $c, $bIdent = False
	For $c = 0 To $nC - 1
		If $c > 0 Then $sColList &= ","
		$sColList &= _SqlIdent($aCols[$c][0])
		If $aCols[$c][5] Then $bIdent = True
	Next
	If $bIdent Then
		If Not _SetIdentityInsert($sFull, True) Then Return False
	EndIf

	; Per-table Ortems row filters (resolved once, not per row)
	Local $iOrph1 = -1, $iOrph2 = -1
	Local $aStockTok[0]
	If $g_bOrtemsSafe Then
		Local $aC1[8] = ["E_NOF", "NOF", "BT_NOF", "OF_NOF", "WO_ID", "WOID", "ID_OF", "E_WO"]
		Local $aC2[8] = ["E_NOF2", "NOF2", "BT_NOF2", "OF_NOF2", "WO_ID2", "WOID2", "ID_OF2", "E_WO2"]
		If IsObj($g_dOrph1) Then
			If $g_dOrph1.Count > 0 Then $iOrph1 = _FindColIdx($aCols, $aC1)
		EndIf
		If IsObj($g_dOrph2) Then
			If $g_dOrph2.Count > 0 Then $iOrph2 = _FindColIdx($aCols, $aC2)
		EndIf
		If $sTU = "B_STOC" Then $aStockTok = StringSplit($g_sStockTokens, "|", 2)
	EndIf

	Local $aTup[$g_iInsertRows]
	Local $aIdx[$g_iInsertRows]
	Local $aData, $nRows, $r, $iTup, $sKey, $iTok, $bSkipRow, $sTxt
	Local $hTbl = TimerInit()

	While Not $rs.EOF
		_PumpGui()
		If $g_bAbort Then
			If $bIdent Then _SetIdentityInsert($sFull, False)
			_Log("ABORTED while importing " & $sTable & ".")
			Return False
		EndIf
		$aData = _FetchBlock($rs, $g_iInsertRows, $nF)
		If @error Then ExitLoop
		$nRows = UBound($aData, 2)
		$iTup = 0
		For $r = 0 To $nRows - 1
			$g_tRead += 1
			$bSkipRow = False
			If $iOrph1 >= 0 Then
				$sKey = StringUpper(StringStripWS(String($aData[$aCols[$iOrph1][6]][$r]), 3))
				If $g_dOrph1.Exists($sKey) Then
					$g_tOrph += 1
					$g_iOrphanRowsSkipped += 1
					$bSkipRow = True
				EndIf
			EndIf
			If Not $bSkipRow And $iOrph2 >= 0 Then
				$sKey = StringUpper(StringStripWS(String($aData[$aCols[$iOrph2][6]][$r]), 3))
				If $g_dOrph2.Exists($sKey) Then
					$g_tOrph += 1
					$g_iOrphanRowsSkipped += 1
					$bSkipRow = True
				EndIf
			EndIf
			If Not $bSkipRow And UBound($aStockTok) > 0 Then
				$sTxt = _RowSearchText($aData, $r)
				For $iTok = 0 To UBound($aStockTok) - 1
					If $aStockTok[$iTok] <> "" And StringInStr($sTxt, StringUpper($aStockTok[$iTok])) Then
						_Warn("Ortems safe mode: quarantined B_STOC row (PL_0451 invalid inventory movement): " & _RowSnapshot($aData, $r, $aCols, 300))
						$g_tQuar += 1
						$g_iQuarantinedRows += 1
						$bSkipRow = True
						ExitLoop
					EndIf
				Next
			EndIf
			If $bSkipRow Then
				$g_iSkippedRows += 1
				ContinueLoop
			EndIf
			$aTup[$iTup] = _BuildTuple($aData, $r, $aCols, $sTU)
			$aIdx[$iTup] = $r
			$iTup += 1
		Next

		If $iTup > 0 Then _InsertBatch($sFull, $sColList, $aTup, $aIdx, $iTup, $aData, $aCols, $sTU, $sSchema, $sTable)
		$g_iRowsDoneTotal += $nRows
		$g_sProgText = $sTable & "   " & _Num($g_tRead) & IIf_Total($iSrcRows) & "   inserted " & _Num($g_tIns) & "   skipped " & _Num($g_tDup + $g_tSkip + $g_tQuar + $g_tOrph)
		_ProgressUpdate()
		If $g_iErrorCount >= $g_iMaxErrors Then
			If $bIdent Then _SetIdentityInsert($sFull, False)
			Return False
		EndIf
	WEnd

	If $bIdent Then _SetIdentityInsert($sFull, False)
	_Log("Imported " & $sTable & " | read " & _Num($g_tRead) & " | inserted " & _Num($g_tIns) & " | duplicates " & _Num($g_tDup) & " | orphan WO " & _Num($g_tOrph) & " | quarantined " & _Num($g_tQuar) & " | failed " & _Num($g_tSkip) & " | " & _Fmt(TimerDiff($hTbl)))
	Return ($g_tSkip = 0)
EndFunc   ;==>_ImportTable

Func IIf_Total($iTotal)
	If $iTotal > 0 Then Return " / " & _Num($iTotal)
	Return ""
EndFunc   ;==>IIf_Total

; One multi-row INSERT per block. If SQL Server rejects the block, the rows are retried one by one
; so that only the really bad rows are reported.
Func _InsertBatch($sFull, $sColList, ByRef $aTup, ByRef $aIdx, $iCount, ByRef $aData, ByRef $aCols, $sTU, $sSchema, $sTable)
	Local $sHead = "INSERT INTO " & $sFull & " (" & $sColList & ") VALUES "
	Local $iFrom = 0
	Local $iTo, $i, $sVals, $iLen
	While $iFrom < $iCount
		$sVals = $aTup[$iFrom]
		$iLen = StringLen($sVals)
		$iTo = $iFrom
		For $i = $iFrom + 1 To $iCount - 1
			If $iLen > 1500000 Then ExitLoop
			$sVals &= "," & $aTup[$i]
			$iLen += StringLen($aTup[$i]) + 1
			$iTo = $i
		Next
		_SqlExec($sHead & $sVals, False, False, False)
		If Not $g_bLastSqlExecFailed Then
			$g_tIns += ($iTo - $iFrom + 1)
			$g_iInsertedRows += ($iTo - $iFrom + 1)
		Else
			_Verbose("Batch of " & ($iTo - $iFrom + 1) & " rows rejected for " & $sTable & " (" & $g_sLastNative & "). Retrying row by row.")
			For $i = $iFrom To $iTo
				If $g_bAbort Then ExitLoop
				_InsertSingle($sFull, $sColList, $aTup[$i], $aData, $aIdx[$i], $aCols, $sTU, $sSchema, $sTable)
				If Mod($i, 50) = 0 Then _PumpGui()
			Next
		EndIf
		$iFrom = $iTo + 1
		If $g_bAbort Then ExitLoop
	WEnd
EndFunc   ;==>_InsertBatch

Func _InsertSingle($sFull, $sColList, $sTuple, ByRef $aData, $r, ByRef $aCols, $sTU, $sSchema, $sTable)
	Local $sIns = "INSERT INTO " & $sFull & " (" & $sColList & ") VALUES " & $sTuple
	Local $sPkWhere = ""
	If $g_bSkipDup Then
		$sPkWhere = _BuildPkWhere($aData, $r, $aCols, $sTU)
		If $sPkWhere <> "" And _RowExistsByPk($sFull, $sPkWhere) Then
			$g_tDup += 1
			$g_iSkippedDuplicates += 1
			Return
		EndIf
	EndIf

	_SqlExec($sIns, False, False, False)
	If Not $g_bLastSqlExecFailed Then
		$g_tIns += 1
		$g_iInsertedRows += 1
		Return
	EndIf
	Local $sNative = $g_sLastNative
	Local $sText = $g_sLastAdoErrorText

	; Ortems relational repair: E_OF_VER row referencing a missing B_VER_ART version header.
	If StringInStr($sNative, "547|") And ($sTU = "E_OF_VER" Or $sTU = "E_OF_VER2") And StringInStr($sText, "FK2_E_OF_VER") Then
		If _EnsureOrtemsParent_B_VER_ART($sSchema, $aData, $r, $aCols) Then
			_SqlExec($sIns, False, False, False)
			If Not $g_bLastSqlExecFailed Then
				$g_tIns += 1
				$g_iInsertedRows += 1
				Return
			EndIf
			$sNative = $g_sLastNative
			$sText = $g_sLastAdoErrorText
		EndIf
	EndIf

	; A duplicate-key error only counts as "harmless" when the row really exists in the target.
	If $g_bSkipDup And (StringInStr($sNative, "2627|") Or StringInStr($sNative, "2601|")) Then
		If $sPkWhere = "" Then $sPkWhere = _BuildPkWhere($aData, $r, $aCols, $sTU)
		If $sPkWhere <> "" And _RowExistsByPk($sFull, $sPkWhere) Then
			$g_tDup += 1
			$g_iSkippedDuplicates += 1
			Return
		EndIf
	EndIf

	$g_tSkip += 1
	$g_iSkippedRows += 1
	_CountError()
	_Log("INSERT FAILED in " & $sTable & ": " & StringStripWS(StringReplace($sText, @CRLF, " "), 7))
	_Log("   Source row: " & _RowSnapshot($aData, $r, $aCols, 1500))
EndFunc   ;==>_InsertSingle

; ===========================================================================
; Ortems safety rules
; PL_0170 (orphan WO), PL_0439 (export date format), PL_0445 (B_DT), PL_0451 (B_STOC),
; FK2_E_OF_VER repair and VER_EFFET_DEBUT resolution.
; ===========================================================================
Func _AddKeysToDict(ByRef $d, ByRef $a)
	Local $i, $k
	For $i = 0 To UBound($a) - 1
		$k = StringUpper(StringStripWS(String($a[$i]), 3))
		If $k <> "" And Not $d.Exists($k) Then $d.Add($k, 1)
	Next
EndFunc   ;==>_AddKeysToDict

Func _GetFirebirdOrphanWoIds($sHeaderTable, $sHeaderCol, $sPhaseTable, $sPhaseCol, $sPhaseNoCol)
	Local $a[0]
	Local $sPhaseFilter = ""
	If $sPhaseNoCol <> "" Then $sPhaseFilter = " AND p." & $sPhaseNoCol & " IS NOT NULL AND TRIM(CAST(p." & $sPhaseNoCol & " AS VARCHAR(255))) <> '' "
	Local $sSql = "SELECT DISTINCT CAST(h." & $sHeaderCol & " AS VARCHAR(255)) AS WO_ID FROM " & $sHeaderTable & " h " & _
			"WHERE h." & $sHeaderCol & " IS NOT NULL AND TRIM(CAST(h." & $sHeaderCol & " AS VARCHAR(255))) <> '' " & _
			"AND NOT EXISTS (SELECT 1 FROM " & $sPhaseTable & " p WHERE p." & $sPhaseCol & " IS NOT NULL " & _
			"AND TRIM(CAST(p." & $sPhaseCol & " AS VARCHAR(255))) = TRIM(CAST(h." & $sHeaderCol & " AS VARCHAR(255)))" & $sPhaseFilter & ") ORDER BY 1"
	Local $rs = _FbQuery($sSql, "orphan WO check")
	If @error Or Not IsObj($rs) Then
		_Warn("Ortems pre-flight: could not validate WO header/phase correspondence in Firebird (" & $sHeaderTable & "/" & $sPhaseTable & ").")
		Return SetError(1, 0, $a)
	EndIf
	While Not $rs.EOF
		_AppendUniqueText($a, StringStripWS(String($rs.Fields(0).Value), 3))
		$rs.MoveNext()
	WEnd
	Return $a
EndFunc   ;==>_GetFirebirdOrphanWoIds

; Fills $g_dOrph1 (current plan) and $g_dOrph2 (scenario). Returns the total count of orphan WO ids.
Func _BuildOrtemsSourceOrphanLists($bVerbose = True)
	$g_dOrph1 = ObjCreate("Scripting.Dictionary")
	$g_dOrph2 = ObjCreate("Scripting.Dictionary")
	Local $a1[0], $a2[0]
	Local $sPh, $i

	If _FirebirdTableExists("E_OF") And _FirebirdTableExists("B_BT") And _FirebirdColumnExists("E_OF", "E_NOF") And _FirebirdColumnExists("B_BT", "E_NOF") Then
		$sPh = ""
		If _FirebirdColumnExists("B_BT", "BT_NOPHASE") Then $sPh = "BT_NOPHASE"
		$a1 = _GetFirebirdOrphanWoIds("E_OF", "E_NOF", "B_BT", "E_NOF", $sPh)
		_AddKeysToDict($g_dOrph1, $a1)
		If UBound($a1) > 0 Then
			_Warn("Ortems pre-flight: " & UBound($a1) & " current WO header(s) in E_OF have no phase in B_BT. Their chains will be skipped (prevents PL_0170).")
			For $i = 0 To UBound($a1) - 1
				If $i >= 30 Then
					_Log("   ... and " & (UBound($a1) - 30) & " more orphan WO(s).")
					ExitLoop
				EndIf
				_Log("   orphan WO: " & $a1[$i])
			Next
		ElseIf $bVerbose Then
			_Log("Ortems pre-flight: E_OF / B_BT correspondence OK.")
		EndIf
	EndIf

	If _FirebirdTableExists("E_OF2") And _FirebirdTableExists("B_BT2") And _FirebirdColumnExists("E_OF2", "E_NOF2") And _FirebirdColumnExists("B_BT2", "E_NOF2") Then
		$sPh = ""
		If _FirebirdColumnExists("B_BT2", "BT_NOPHASE2") Then $sPh = "BT_NOPHASE2"
		$a2 = _GetFirebirdOrphanWoIds("E_OF2", "E_NOF2", "B_BT2", "E_NOF2", $sPh)
		_AddKeysToDict($g_dOrph2, $a2)
		If UBound($a2) > 0 Then
			_Warn("Ortems pre-flight: " & UBound($a2) & " scenario WO header(s) in E_OF2 have no phase in B_BT2. Their chains will be skipped (prevents PL_0170).")
			For $i = 0 To UBound($a2) - 1
				If $i >= 30 Then
					_Log("   ... and " & (UBound($a2) - 30) & " more orphan scenario WO(s).")
					ExitLoop
				EndIf
				_Log("   orphan scenario WO: " & $a2[$i])
			Next
		ElseIf $bVerbose Then
			_Log("Ortems pre-flight: E_OF2 / B_BT2 correspondence OK.")
		EndIf
	EndIf
	Return $g_dOrph1.Count + $g_dOrph2.Count
EndFunc   ;==>_BuildOrtemsSourceOrphanLists

; ---------------------------------------------------------------------------
; Effectivity start date for E_OF_VER / E_OF_VER2 (VER_EFFET_DEBUT / VER_EFFET_DEBUT2)
; ---------------------------------------------------------------------------
Func _GetFirebirdWoEffectiveStartDate($sWo, $bScenario)
	Local $sWoClean = StringStripWS(String($sWo), 3)
	If $sWoClean = "" Then Return ""
	If Not IsObj($g_dWoStartCache) Then $g_dWoStartCache = ObjCreate("Scripting.Dictionary")
	Local $sKey = _IIf($bScenario, "2|", "1|") & StringUpper($sWoClean)
	If $g_dWoStartCache.Exists($sKey) Then Return $g_dWoStartCache.Item($sKey)

	Local $sTable = _IIf($bScenario, "E_OF2", "E_OF")
	Local $sResolved = ""
	If _FirebirdTableExists($sTable) Then
		Local $aKey1[8] = ["E_NOF", "NOF", "OF_NOF", "WO_ID", "WOID", "ID_OF", "NOF_OF", "E_WO"]
		Local $aKey2[8] = ["E_NOF2", "E_NOF", "NOF2", "OF_NOF2", "WO_ID2", "WOID2", "ID_OF2", "NOF_OF2"]
		Local $aD1[18] = ["OF_DATE_DEBUT", "OF_DEBUT", "DATE_DEBUT", "DATE_LANCEMENT", "OF_DATE_LANCEMENT", "DATE_CREATION", "OF_DATE_CREATION", "EFFET_DEBUT", "START_DATE", _
				"OF_DATE_DEBUT2", "OF_DEBUT2", "DATE_DEBUT2", "DATE_LANCEMENT2", "OF_DATE_LANCEMENT2", "DATE_CREATION2", "OF_DATE_CREATION2", "EFFET_DEBUT2", "START_DATE2"]
		Local $aD2[18] = ["OF_DATE_DEBUT2", "OF_DEBUT2", "DATE_DEBUT2", "DATE_LANCEMENT2", "OF_DATE_LANCEMENT2", "DATE_CREATION2", "OF_DATE_CREATION2", "EFFET_DEBUT2", "START_DATE2", _
				"OF_DATE_DEBUT", "OF_DEBUT", "DATE_DEBUT", "DATE_LANCEMENT", "OF_DATE_LANCEMENT", "DATE_CREATION", "OF_DATE_CREATION", "EFFET_DEBUT", "START_DATE"]
		Local $sKeyCol
		If $bScenario Then
			$sKeyCol = _FindFirebirdColumn($sTable, $aKey2)
		Else
			$sKeyCol = _FindFirebirdColumn($sTable, $aKey1)
		EndIf
		If $sKeyCol <> "" Then
			Local $i, $sDc, $rsD
			For $i = 0 To 17
				If $bScenario Then
					$sDc = $aD2[$i]
				Else
					$sDc = $aD1[$i]
				EndIf
				If Not _FirebirdColumnExists($sTable, $sDc) Then ContinueLoop
				$rsD = _FbQuery("SELECT FIRST 1 CAST(" & $sDc & " AS VARCHAR(50)) FROM " & $sTable & " WHERE " & $sDc & " IS NOT NULL AND TRIM(CAST(" & $sKeyCol & " AS VARCHAR(255))) = '" & StringReplace($sWoClean, "'", "''") & "' ORDER BY " & $sDc, "WO effective start")
				If Not @error And IsObj($rsD) Then
					If Not $rsD.EOF Then
						$sResolved = _ToIsoDateTime($rsD.Fields(0).Value)
						If $sResolved <> "" Then ExitLoop
					EndIf
				EndIf
			Next
		EndIf
	EndIf
	$g_dWoStartCache.Add($sKey, $sResolved)
	Return $sResolved
EndFunc   ;==>_GetFirebirdWoEffectiveStartDate

Func _ColValueByNames(ByRef $aData, $r, ByRef $aCols, ByRef $aNames)
	Local $i, $c, $v, $s
	For $i = 0 To UBound($aNames) - 1
		For $c = 0 To UBound($aCols) - 1
			If $aCols[$c][6] < 0 Then ContinueLoop
			If StringUpper($aCols[$c][0]) <> $aNames[$i] Then ContinueLoop
			$v = $aData[$aCols[$c][6]][$r]
			If _IsNull($v) Or IsObj($v) Then ContinueLoop
			$s = StringStripWS(String($v), 3)
			If $s <> "" Then Return $s
		Next
	Next
	Return ""
EndFunc   ;==>_ColValueByNames

; Returns an ISO date for the effectivity columns, or "" when nothing could be resolved.
Func _OrtemsEffIso($sTU, ByRef $aData, $r, ByRef $aCols, $bCount)
	Local $bScenario = ($sTU = "E_OF_VER2")
	Local $aLocal[14] = ["VER_EFFET_DEBUT", "VER_EFFET_DEBUT2", "EFFET_DEBUT", "EFFET_DEBUT2", "DATE_DEBUT", "DATE_DEBUT2", "VER_DATE_DEBUT", "VER_DATE_DEBUT2", "OF_DATE_DEBUT", "OF_DATE_DEBUT2", "OF_DEBUT", "OF_DEBUT2", "DEBUT", "DEBUT2"]
	Local $aWo[14] = ["E_NOF", "E_NOF2", "NOF", "NOF2", "OF_NOF", "OF_NOF2", "WO_ID", "WO_ID2", "WOID", "WOID2", "ID_OF", "ID_OF2", "NOF_OF", "NOF_OF2"]
	Local $aMore[12] = ["DATE_LANCEMENT", "DATE_LANCEMENT2", "OF_DATE_LANCEMENT", "OF_DATE_LANCEMENT2", "DATE_CREATION", "DATE_CREATION2", "OF_DATE_CREATION", "OF_DATE_CREATION2", "CREATION_DATE", "CREATION_DATE2", "START_DATE", "START_DATE2"]
	Local $sIso = ""
	Local $sTxt = _ColValueByNames($aData, $r, $aCols, $aLocal)
	If $sTxt <> "" Then $sIso = _ToIsoDateTime($sTxt)
	If $sIso = "" Then
		$sTxt = _ColValueByNames($aData, $r, $aCols, $aWo)
		If $sTxt <> "" Then $sIso = _GetFirebirdWoEffectiveStartDate($sTxt, $bScenario)
	EndIf
	If $sIso = "" Then
		$sTxt = _ColValueByNames($aData, $r, $aCols, $aMore)
		If $sTxt <> "" Then $sIso = _ToIsoDateTime($sTxt)
	EndIf
	If $sIso <> "" And $bCount Then $g_iEffFixups += 1
	Return $sIso
EndFunc   ;==>_OrtemsEffIso

; Literal for a flagged effectivity column: own value first, then the WO chain, then the normal NULL rules.
Func _OrtemsEffLiteral($sTU, ByRef $aData, $r, ByRef $aCols, $sColName, $bLog)
	Local $iso = _OrtemsEffIso($sTU, $aData, $r, $aCols, $bLog)
	If $iso <> "" Then Return "'" & $iso & "'"
	Local $c
	For $c = 0 To UBound($aCols) - 1
		If $aCols[$c][0] = $sColName Then Return _NullRep($aCols[$c][7], $aCols[$c][2], $aCols[$c][3], $aCols[$c][1])
	Next
	Return "NULL"
EndFunc   ;==>_OrtemsEffLiteral

; ---------------------------------------------------------------------------
; FK2_E_OF_VER: insert a minimal B_VER_ART parent row when E_OF_VER references a missing one
; ---------------------------------------------------------------------------
Func _MandatoryFallback($cat, $sType)
	Switch $cat
		Case "N", "X"
			Return "0"
		Case "D"
			If $sType = "time" Then Return "'00:00:00'"
			Return "'1900-01-01 00:00:00'"
		Case "B"
			Return "0x"
	EndSwitch
	Return "N''"
EndFunc   ;==>_MandatoryFallback

Func _EnsureOrtemsParent_B_VER_ART($sSchema, ByRef $aData, $r, ByRef $aCols)
	If Not _TargetTableExists($sSchema, "B_VER_ART") Then Return False
	Local $sTgt = _TgtName($sSchema, "B_VER_ART")
	Local $aMeta = _GetTargetMeta($sSchema, $sTgt)
	If @error Then Return False
	Local $sFull = _SqlIdent($sSchema) & "." & _SqlIdent($sTgt)
	Local $i, $c, $bFound, $lit
	Local $sWhere = ""
	Local $sCols = ""
	Local $sVals = ""
	Local $iPk = 0

	For $i = 0 To UBound($aMeta) - 1
		If Not $aMeta[$i][4] Then ContinueLoop
		If $aMeta[$i][5] Then Return False
		$iPk += 1
		$bFound = False
		For $c = 0 To UBound($aCols) - 1
			If $aCols[$c][6] >= 0 And StringUpper($aCols[$c][0]) = StringUpper($aMeta[$i][0]) Then
				$lit = _Lit($aData[$aCols[$c][6]][$r], $aMeta[$i][7], $aMeta[$i][2], $aMeta[$i][3], $aMeta[$i][1])
				$bFound = True
				ExitLoop
			EndIf
		Next
		If Not $bFound Or $lit = "NULL" Or $lit = "DEFAULT" Then Return False
		If $sWhere <> "" Then $sWhere &= " AND "
		$sWhere &= _SqlIdent($aMeta[$i][0]) & " = " & $lit
		If $sCols <> "" Then
			$sCols &= ","
			$sVals &= ","
		EndIf
		$sCols &= _SqlIdent($aMeta[$i][0])
		$sVals &= $lit
	Next
	If $iPk = 0 Then Return False
	If _RowExistsByPk($sFull, $sWhere) Then Return True

	; other mandatory columns get safe values
	For $i = 0 To UBound($aMeta) - 1
		If $aMeta[$i][4] Or $aMeta[$i][2] Or $aMeta[$i][3] Or $aMeta[$i][5] Or $aMeta[$i][6] Or $aMeta[$i][7] = "S" Then ContinueLoop
		$bFound = False
		For $c = 0 To UBound($aCols) - 1
			If $aCols[$c][6] >= 0 And StringUpper($aCols[$c][0]) = StringUpper($aMeta[$i][0]) Then
				$lit = _Lit($aData[$aCols[$c][6]][$r], $aMeta[$i][7], $aMeta[$i][2], $aMeta[$i][3], $aMeta[$i][1])
				$bFound = True
				ExitLoop
			EndIf
		Next
		If Not $bFound Or $lit = "NULL" Or $lit = "DEFAULT" Then $lit = _MandatoryFallback($aMeta[$i][7], $aMeta[$i][1])
		$sCols &= "," & _SqlIdent($aMeta[$i][0])
		$sVals &= "," & $lit
	Next
	_Warn("Ortems repair: inserting missing parent row into B_VER_ART to satisfy FK2_E_OF_VER (" & _Shorten($sWhere, 200) & ").")
	_SqlExec("INSERT INTO " & $sFull & " (" & $sCols & ") VALUES (" & $sVals & ")", False, True, False)
	If $g_bLastSqlExecFailed Then
		_Log("ERROR: could not insert the B_VER_ART parent row.")
		Return False
	EndIf
	Return True
EndFunc   ;==>_EnsureOrtemsParent_B_VER_ART

; ---------------------------------------------------------------------------
; PL_0170 safety net on the TARGET: remove WO chains without phases
; ---------------------------------------------------------------------------
Func _GetOrphanWoIds($sSchema, $sHeaderTable, $sHeaderCol, $sPhaseTable, $sPhaseCol, $sPhaseNoCol)
	Local $a[0]
	Local $sPhaseFilter = ""
	If $sPhaseNoCol <> "" Then $sPhaseFilter = " AND p.[" & $sPhaseNoCol & "] IS NOT NULL AND LTRIM(RTRIM(CONVERT(NVARCHAR(255), p.[" & $sPhaseNoCol & "]))) <> N'' "
	Local $sHdr = "LTRIM(RTRIM(CONVERT(NVARCHAR(255), h.[" & $sHeaderCol & "])))"
	Local $sPh = "LTRIM(RTRIM(CONVERT(NVARCHAR(255), p.[" & $sPhaseCol & "])))"
	Local $sSql = "SELECT DISTINCT " & $sHdr & " FROM " & _SqlIdent($sSchema) & "." & _SqlIdent($sHeaderTable) & " h WHERE h.[" & $sHeaderCol & "] IS NOT NULL AND " & $sHdr & " <> N'' " & _
			"AND NOT EXISTS (SELECT 1 FROM " & _SqlIdent($sSchema) & "." & _SqlIdent($sPhaseTable) & " p WHERE p.[" & $sPhaseCol & "] IS NOT NULL AND " & $sPh & " = " & $sHdr & $sPhaseFilter & ")"
	Local $rs = _SqlQuery($sSql)
	If @error Or Not IsObj($rs) Then Return $a
	While Not $rs.EOF
		_AppendUniqueText($a, StringStripWS(String($rs.Fields(0).Value), 3))
		$rs.MoveNext()
	WEnd
	Return $a
EndFunc   ;==>_GetOrphanWoIds

Func _BuildUnicodeInList(ByRef $aVals, $iFrom, $iTo)
	Local $s = ""
	Local $i, $sVal
	For $i = $iFrom To $iTo
		$sVal = StringStripWS(String($aVals[$i]), 3)
		If $sVal = "" Then ContinueLoop
		If $s <> "" Then $s &= ","
		$s &= "N'" & StringReplace($sVal, "'", "''") & "'"
	Next
	Return $s
EndFunc   ;==>_BuildUnicodeInList

Func _DeleteRowsByWoIds($sSchema, ByRef $aWoIds)
	If UBound($aWoIds) = 0 Then Return True
	Local $sColList = ""
	Local $aWoCols[20] = ["E_NOF", "E_NOF2", "NOF", "NOF2", "BT_NOF", "BT_NOF2", "OF_NOF", "OF_NOF2", "WO_ID", "WO_ID2", "WOID", "WOID2", "ID_OF", "ID_OF2", "E_WO", "E_WO2", "NOF_OF", "NOF_OF2", "ORDER_NO", "ORDER_NO2"]
	Local $i, $j, $sIn
	For $i = 0 To UBound($aWoCols) - 1
		If $sColList <> "" Then $sColList &= ","
		$sColList &= _SqlQuote($aWoCols[$i])
	Next
	Local $rs = _SqlQuery("SELECT t.name, c.name FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id JOIN sys.columns c ON c.object_id = t.object_id " & _
			"WHERE s.name = " & _SqlQuote($sSchema) & " AND c.name IN (" & $sColList & ") ORDER BY t.name, c.name")
	If @error Or Not IsObj($rs) Then Return False
	Local $aPairs[0][2]
	Local $n
	While Not $rs.EOF
		$n = UBound($aPairs)
		ReDim $aPairs[$n + 1][2]
		$aPairs[$n][0] = String($rs.Fields(0).Value)
		$aPairs[$n][1] = String($rs.Fields(1).Value)
		$rs.MoveNext()
	WEnd
	Local $bOk = True
	Local $iTo
	For $i = 0 To UBound($aPairs) - 1
		For $j = 0 To UBound($aWoIds) - 1 Step 400
			$iTo = $j + 399
			If $iTo > UBound($aWoIds) - 1 Then $iTo = UBound($aWoIds) - 1
			$sIn = _BuildUnicodeInList($aWoIds, $j, $iTo)
			If $sIn = "" Then ContinueLoop
			_SqlExec("DELETE FROM " & _SqlIdent($sSchema) & "." & _SqlIdent($aPairs[$i][0]) & " WHERE LTRIM(RTRIM(CONVERT(NVARCHAR(255), " & _SqlIdent($aPairs[$i][1]) & "))) IN (" & $sIn & ");", False, True)
			If $g_bLastSqlExecFailed Then
				_Warn("Orphan WO cleanup failed on " & $aPairs[$i][0] & "." & $aPairs[$i][1] & ".")
				$bOk = False
			EndIf
		Next
	Next
	Return $bOk
EndFunc   ;==>_DeleteRowsByWoIds

Func _FixOrtemsOrphanWOs($sSchema, ByRef $aTables)
	Local $aAll[0]
	Local $aCh1[4] = ["E_NOF", "NOF", "WO_ID", "ID_OF"]
	Local $aCp1[5] = ["E_NOF", "NOF", "BT_NOF", "WO_ID", "ID_OF"]
	Local $aPn1[5] = ["BT_NOPHASE", "NOPHASE", "NO_PHASE", "PHASE", "PHASE_ID"]
	Local $aCh2[4] = ["E_NOF2", "E_NOF", "NOF2", "WO_ID"]
	Local $aCp2[5] = ["E_NOF2", "E_NOF", "NOF2", "BT_NOF2", "WO_ID"]
	Local $aPn2[5] = ["BT_NOPHASE2", "BT_NOPHASE", "NOPHASE2", "NO_PHASE2", "PHASE_ID2"]
	Local $sH, $sP, $sN, $aO, $i

	If _TargetTableExists($sSchema, "E_OF") And _TargetTableExists($sSchema, "B_BT") Then
		$sH = _FindTargetColumn($sSchema, "E_OF", $aCh1)
		$sP = _FindTargetColumn($sSchema, "B_BT", $aCp1)
		$sN = _FindTargetColumn($sSchema, "B_BT", $aPn1)
		If $sH <> "" And $sP <> "" Then
			$aO = _GetOrphanWoIds($sSchema, "E_OF", $sH, "B_BT", $sP, $sN)
			For $i = 0 To UBound($aO) - 1
				_AppendUniqueText($aAll, $aO[$i])
			Next
		EndIf
	EndIf
	If _TargetTableExists($sSchema, "E_OF2") And _TargetTableExists($sSchema, "B_BT2") Then
		$sH = _FindTargetColumn($sSchema, "E_OF2", $aCh2)
		$sP = _FindTargetColumn($sSchema, "B_BT2", $aCp2)
		$sN = _FindTargetColumn($sSchema, "B_BT2", $aPn2)
		If $sH <> "" And $sP <> "" Then
			$aO = _GetOrphanWoIds($sSchema, "E_OF2", $sH, "B_BT2", $sP, $sN)
			For $i = 0 To UBound($aO) - 1
				_AppendUniqueText($aAll, $aO[$i])
			Next
		EndIf
	EndIf
	If UBound($aAll) = 0 Then
		_Log("Ortems PL_0170 check: target has no WO header without phases.")
		Return True
	EndIf
	_Warn("Ortems PL_0170 safety net: " & UBound($aAll) & " WO(s) in the target have no phases and will be removed from all WO tables.")
	Local $bOk = True
	If Not _SetConstraintsForTables($aTables, $sSchema, False) Then $bOk = False
	If Not _SetTriggersForTables($aTables, $sSchema, False) Then $bOk = False
	If Not _DeleteRowsByWoIds($sSchema, $aAll) Then $bOk = False
	If Not _SetTriggersForTables($aTables, $sSchema, True) Then $bOk = False
	If Not _SetConstraintsForTables($aTables, $sSchema, True) Then $bOk = False
	Return $bOk
EndFunc   ;==>_FixOrtemsOrphanWOs

; ---------------------------------------------------------------------------
; PL_0439: export date-format parameters stored as text (DEFAULT / yyyy-MM-dd) instead of a numeric code
; Only the tables that were imported are scanned, and only one scan per table.
; ---------------------------------------------------------------------------
Func _OrtemsNameContainsAny($sNameU, $sPipeList)
	Local $aTok = StringSplit($sPipeList, "|", 2)
	Local $i
	For $i = 0 To UBound($aTok) - 1
		If $aTok[$i] <> "" And StringInStr($sNameU, $aTok[$i]) > 0 Then Return True
	Next
	Return False
EndFunc   ;==>_OrtemsNameContainsAny

Func _OrtemsNameLooksDateFormat($sNameU)
	If _OrtemsNameContainsAny($sNameU, "DATE_FORMAT|FORMAT_DATE|DATEFMT|FMTDATE|DATE_FMT|FMT_DATE|DATE_MASK|MASK_DATE|DAT_FORMAT|FORMAT_DAT") Then Return True
	If StringInStr($sNameU, "DATE") And _OrtemsNameContainsAny($sNameU, "FORMAT|FMT|MASK") Then Return True
	If StringInStr($sNameU, "DAT") And StringInStr($sNameU, "FORMAT") Then Return True
	Return False
EndFunc   ;==>_OrtemsNameLooksDateFormat

Func _OrtemsNameLooksGenericValueColumn($sNameU)
	If $sNameU = "V" Or $sNameU = "VAL" Then Return True
	If StringInStr($sNameU, "VALUE") Or StringInStr($sNameU, "VALEUR") Then Return True
	If StringInStr($sNameU, "PARAM") And StringInStr($sNameU, "VAL") Then Return True
	Return False
EndFunc   ;==>_OrtemsNameLooksGenericValueColumn

Func _RowTextExpr(ByRef $aNames)
	Local $s = ""
	Local $i
	For $i = 0 To UBound($aNames) - 1
		If $i >= 40 Then ExitLoop
		If $s <> "" Then $s &= " + N' ' + "
		$s &= "ISNULL(CONVERT(NVARCHAR(4000), " & _SqlIdent($aNames[$i]) & "), N'')"
	Next
	If $s = "" Then $s = "N''"
	Return "(" & $s & ")"
EndFunc   ;==>_RowTextExpr

Func _Pl0439RepairScope($sTable, $sCol, $sRowExpr)
	Local $tU = StringUpper($sTable)
	Local $cU = StringUpper($sCol)
	Local $sUp = "UPPER(" & $sRowExpr & ")"
	Local $bTblExp = _OrtemsNameContainsAny($tU, "EXP|EXPORT")
	Local $bTblPar = _OrtemsNameContainsAny($tU, "PARAM|PARM|PREF|OPTION|SETTING|CONFIG|CFG|USER|UTIL|ETAT|REPORT")
	Local $bColFmt = _OrtemsNameLooksDateFormat($cU)
	Local $bColVal = _OrtemsNameLooksGenericValueColumn($cU)
	Local $bColFmtRel = _OrtemsNameContainsAny($cU, "FORMAT|FMT|MASK|PATTERN")
	Local $sRowFmt = "((" & $sUp & " LIKE N'%DATE%' AND (" & $sUp & " LIKE N'%FORMAT%' OR " & $sUp & " LIKE N'%FMT%' OR " & $sUp & " LIKE N'%MASK%' OR " & $sUp & " LIKE N'%PATTERN%'))" & _
			" OR " & $sUp & " LIKE N'%DATE_FORMAT%' OR " & $sUp & " LIKE N'%FORMAT_DATE%' OR " & $sUp & " LIKE N'%DATE MASK%' OR " & $sUp & " LIKE N'%DATE_MASK%' OR " & $sUp & " LIKE N'%DATEFMT%')"
	Local $sRowExp = "(" & $sUp & " LIKE N'%EXPORT%' OR " & $sUp & " LIKE N'%EXP[_]%' OR " & $sUp & " LIKE N'%EXP-%')"
	If $bColFmt Then Return "1=1"
	If $bTblExp And ($bColVal Or $bColFmtRel) Then Return "1=1"
	If $bTblPar And ($bColVal Or $bColFmtRel) Then Return "(" & $sRowFmt & " OR " & $sRowExp & ")"
	Return $sRowFmt
EndFunc   ;==>_Pl0439RepairScope

Func _FixOrtemsExportDateFormatDefaults($sSchema, ByRef $aTables)
	Local $bOk = True
	Local $iFound = 0
	Local $iT, $i, $j, $k, $rs, $sSql, $sBad, $sTable, $sTgt, $sFull, $sCol
	Local $sUpdate, $sWhere, $sScope, $sRowExpr, $iCnt, $sRepair
	Local $sSelect

	_Log("Ortems PL_0439 guard: scanning imported tables for text values DEFAULT / yyyy-MM-dd in export date-format parameters.")
	For $iT = 0 To UBound($aTables) - 1
		_PumpGui()
		If $g_bAbort Then ExitLoop
		$sTable = $aTables[$iT]
		If Not _TargetTableExists($sSchema, $sTable) Then ContinueLoop
		$sTgt = _TgtName($sSchema, $sTable)
		$sFull = _SqlIdent($sSchema) & "." & _SqlIdent($sTgt)

		; text columns long enough to hold the bad values (>= 7 chars)
		$rs = _SqlQuery("SELECT c.name FROM sys.columns c JOIN sys.types ty ON ty.user_type_id = c.system_type_id WHERE c.object_id = OBJECT_ID(N" & _SqlQuote($sFull) & ") " & _
				"AND ty.name IN ('char','nchar','varchar','nvarchar','text','ntext') " & _
				"AND (c.max_length = -1 OR c.max_length >= 16 OR (ty.name IN ('char','varchar') AND c.max_length >= 7)) ORDER BY c.column_id")
		If @error Or Not IsObj($rs) Then ContinueLoop
		Local $aTxt[0]
		ReDim $aTxt[0]
		While Not $rs.EOF
			_Append1D($aTxt, String($rs.Fields(0).Value))
			$rs.MoveNext()
		WEnd
		If UBound($aTxt) = 0 Then ContinueLoop

		For $j = 0 To UBound($aTxt) - 1 Step 50
			$k = $j + 49
			If $k > UBound($aTxt) - 1 Then $k = UBound($aTxt) - 1
			$sSelect = ""
			For $i = $j To $k
				If $sSelect <> "" Then $sSelect &= ","
				$sBad = "UPPER(LTRIM(RTRIM(CONVERT(NVARCHAR(4000), " & _SqlIdent($aTxt[$i]) & "))))"
				$sSelect &= "SUM(CASE WHEN " & $sBad & " IN (N'DEFAULT', N'YYYY-MM-DD') THEN 1 ELSE 0 END)"
			Next
			$rs = _SqlQuery("SELECT " & $sSelect & " FROM " & $sFull)
			If @error Or Not IsObj($rs) Then
				_Warn("Ortems PL_0439 guard: could not scan " & $sTable & ".")
				$bOk = False
				ContinueLoop
			EndIf
			If $rs.EOF Then ContinueLoop
			Local $aCnt[$k - $j + 1]
			For $i = 0 To $k - $j
				If _IsNull($rs.Fields($i).Value) Then
					$aCnt[$i] = 0
				Else
					$aCnt[$i] = Int($rs.Fields($i).Value)
				EndIf
			Next
			For $i = 0 To $k - $j
				$iCnt = $aCnt[$i]
				If $iCnt <= 0 Then ContinueLoop
				$sCol = $aTxt[$j + $i]
				$iFound += $iCnt
				$sRowExpr = _RowTextExpr($aTxt)
				$sBad = "UPPER(LTRIM(RTRIM(CONVERT(NVARCHAR(4000), " & _SqlIdent($sCol) & "))))"
				$sScope = _Pl0439RepairScope($sTgt, $sCol, $sRowExpr)
				$sWhere = $sBad & " IN (N'DEFAULT', N'YYYY-MM-DD') AND (" & $sScope & ")"
				$sRepair = $g_sDefaultExportDateFormat
				_Log("Ortems PL_0439 guard: " & $iCnt & " suspicious value(s) in " & $sTgt & "." & $sCol & ".")
				_SqlExec("UPDATE " & $sFull & " SET " & _SqlIdent($sCol) & " = N" & _SqlQuote($sRepair) & " WHERE " & $sWhere, False, True)
				If $g_bLastSqlExecFailed Then
					_Warn("Ortems PL_0439 guard: repair failed on " & $sTgt & "." & $sCol & ".")
					$bOk = False
				Else
					$g_iDateFmtFixups += 1
					_Log("   repaired to numeric code " & $sRepair & " where the row looked like a date-format/export parameter.")
				EndIf
			Next
		Next
	Next
	If $iFound = 0 Then
		_Log("Ortems PL_0439 guard: no invalid date-format text values found.")
	ElseIf $g_iDateFmtFixups = 0 Then
		_Warn("Ortems PL_0439 guard: " & $iFound & " suspicious value(s) found but none matched the automatic repair rules. Send the log so the exact table/column can be mapped.")
	EndIf
	Return $bOk
EndFunc   ;==>_FixOrtemsExportDateFormatDefaults

; ===========================================================================
; Run orchestration
; ===========================================================================
Func _CacheRunOptions()
	_ReadNumericOptions()
	$g_bEmptyAsNull = _IsOn($chkEmptyNull)
	$g_bFallbackNotNull = _IsOn($chkFallback)
	$g_bSkipDup = _IsOn($chkSkipDup)
	$g_bClearMode = _IsOn($chkClear)
EndFunc   ;==>_CacheRunOptions

Func _ResetRunState()
	$g_bAbort = False
	$g_iErrorCount = 0
	$g_iWarningCount = 0
	$g_iSkippedDuplicates = 0
	$g_iSkippedRows = 0
	$g_iSkippedTables = 0
	$g_iInsertedRows = 0
	$g_iQuarantinedRows = 0
	$g_iOrphanRowsSkipped = 0
	$g_iEffFixups = 0
	$g_iDateFmtFixups = 0
	$g_dWoStartCache = ObjCreate("Scripting.Dictionary")
	$g_dOrph1 = ObjCreate("Scripting.Dictionary")
	$g_dOrph2 = ObjCreate("Scripting.Dictionary")
	ReDim $g_aStat[0][9]
	_UpdateCounters()
	$g_hRunTimer = TimerInit()
	_ProgressReset("Preparing...")
EndFunc   ;==>_ResetRunState

; Opens both connections with fresh metadata caches. Returns an empty string on success or the error text.
Func _OpenBothConnections($bNeedSql)
	Local $sGdb = GUICtrlRead($inpGdb)
	If $sGdb = "" Then Return "Please select the Firebird GDB file."
	_CloseFirebird()
	If Not _OpenFirebird() Then Return "The Firebird connection failed. See the log for details."
	If $bNeedSql Then
		_CloseSqlServer()
		If Not _OpenSqlServer() Then Return "The SQL Server connection failed. See the log for details."
	EndIf
	Return ""
EndFunc   ;==>_OpenBothConnections

Func _EndRun()
	_KeepAwake(False)
	$g_bRunning = False
	_CloseLog()
	_SetUiEnabled(True)
	_UpdateCounters()
EndFunc   ;==>_EndRun

Func _FailStart($sTitle, $sMsg)
	_Log("ERROR: " & $sMsg)
	_Status("Status: " & $sMsg)
	GUICtrlSetData($lblProgress, "Stopped before start.")
	_EndRun()
	_ShowReport($sTitle, $sMsg & @CRLF & @CRLF & "Log file: " & $g_sLogFile, $sTitle)
EndFunc   ;==>_FailStart

Func _AddStat($sName, $iSrc, $iMs, $sStatus)
	Local $n = UBound($g_aStat)
	ReDim $g_aStat[$n + 1][9]
	$g_aStat[$n][0] = $sName
	$g_aStat[$n][1] = $iSrc
	$g_aStat[$n][2] = $g_tRead
	$g_aStat[$n][3] = $g_tIns
	$g_aStat[$n][4] = $g_tDup
	$g_aStat[$n][5] = $g_tSkip
	$g_aStat[$n][6] = $g_tQuar + $g_tOrph
	$g_aStat[$n][7] = $iMs
	$g_aStat[$n][8] = $sStatus
EndFunc   ;==>_AddStat

Func _WriteSummaryCsv()
	Local $sDir = @ScriptDir & "\log"
	If Not FileExists($sDir) Then DirCreate($sDir)
	Local $sPath = $sDir & "\Summary_" & _FileStamp() & ".csv"
	Local $h = FileOpen($sPath, 2 + 8 + 128)
	If $h = -1 Then Return ""
	FileWriteLine($h, "Table;SourceRows;Read;Inserted;Duplicates;Failed;QuarantinedOrOrphan;Milliseconds;Status")
	Local $i
	For $i = 0 To UBound($g_aStat) - 1
		FileWriteLine($h, $g_aStat[$i][0] & ";" & $g_aStat[$i][1] & ";" & $g_aStat[$i][2] & ";" & $g_aStat[$i][3] & ";" & $g_aStat[$i][4] & ";" & $g_aStat[$i][5] & ";" & $g_aStat[$i][6] & ";" & $g_aStat[$i][7] & ";" & $g_aStat[$i][8])
	Next
	FileClose($h)
	$g_sLastCsv = $sPath
	Return $sPath
EndFunc   ;==>_WriteSummaryCsv

Func _SourceRowsFor($sTable)
	Local $k = StringUpper($sTable)
	If $g_dTblIdx.Exists($k) Then
		If $g_aTblRows[$g_dTblIdx.Item($k)] >= 0 Then Return $g_aTblRows[$g_dTblIdx.Item($k)]
	EndIf
	Return _GetFirebirdRowCount($sTable)
EndFunc   ;==>_SourceRowsFor

; Applies expansion and ordering exactly as the import does (also used by the pre-flight).
Func _PlanTables(ByRef $aTables, $sSchema)
	If $g_bOrtemsSafe Then
		_ExpandOrtemsRequiredTables($aTables, $sSchema)
		_ExpandSqlForeignKeyParentTables($aTables, $sSchema)
	EndIf
	Local $aOrd = $aTables
	If $g_bOrtemsSafe Then $aOrd = _ApplyOrtemsSemanticOrder($aOrd)
	If _IsOn($chkFkOrder) Or $g_bOrtemsSafe Then $aOrd = _OrderTablesByForeignKeys($aOrd, $sSchema)
	Return $aOrd
EndFunc   ;==>_PlanTables

Func _RunImport()
	_SaveSettings()
	_CacheRunOptions()
	$g_bRunning = True
	_SetUiEnabled(False)
	_ResetRunState()
	_StartLog("Import")
	_KeepAwake(True)
	_Status("Status: Starting import...")
	_Log("=== Import started (Importer v2) ===")

	Local $sErr = _OpenBothConnections(True)
	If $sErr <> "" Then
		_Led($ledFb, 0)
		Return _FailStart("Import not started", $sErr)
	EndIf
	_Led($ledFb, 1)
	_Led($ledSql, 1)
	Local $sSchema = StringStripWS(GUICtrlRead($inpSchema), 3)
	If $sSchema = "" Then $sSchema = "dbo"
	_LoadTargetTables($sSchema)

	Local $aTables = _GetCheckedTables()
	If UBound($aTables) = 0 Then Return _FailStart("Import not started", "No tables are selected. Tick the tables to import first.")
	Local $sDbName = StringStripWS(GUICtrlRead($cmbDb), 3)

	If $g_bClearMode Then
		Local $iAns = MsgBox(262144 + 48 + 4 + 256, "Confirm: clear before load", "All rows of the selected tables (and their Ortems/FK parents) in database [" & $sDbName & "] on " & GUICtrlRead($inpSqlServer) & " will be DELETED before the load." & @CRLF & @CRLF & "Continue?", 0, $hGUI)
		If $iAns <> 6 Then Return _FailStart("Import not started", "Cancelled by the user: clear before load was not confirmed.")
	EndIf

	_Log("Source GDB: " & GUICtrlRead($inpGdb))
	_Log("Target: " & GUICtrlRead($inpSqlServer) & " | DB " & $sDbName & " | schema " & $sSchema & " | driver " & $g_sSqlDriverUsed)
	_Log("Options: clear=" & $g_bClearMode & " skipDup=" & $g_bSkipDup & " fkOrder=" & _IsOn($chkFkOrder) & " emptyNull=" & $g_bEmptyAsNull & " fallback=" & $g_bFallbackNotNull & _
			" triggersOff=" & _IsOn($chkTriggers) & " ortemsSafe=" & $g_bOrtemsSafe & " rowsPerInsert=" & $g_iInsertRows & " maxErrors=" & $g_iMaxErrors & " verbose=" & $g_bVerboseMode)

	Local $aOrdered = _PlanTables($aTables, $sSchema)
	_Log("Tables to load: " & UBound($aOrdered) & " (order: Ortems semantic, then SQL foreign keys).")
	If $g_bOrtemsSafe Then _BuildOrtemsSourceOrphanLists()

	; Plan
	Local $iN = UBound($aOrdered)
	Local $aSrc[$iN]
	Local $i
	$g_iRowsPlanned = 0
	For $i = 0 To $iN - 1
		_PumpGui()
		If $g_bAbort Then ExitLoop
		$aSrc[$i] = _SourceRowsFor($aOrdered[$i])
		If $aSrc[$i] > 0 Then $g_iRowsPlanned += $aSrc[$i]
		_SetTableStatus($aOrdered[$i], "Queued")
	Next
	If $g_bAbort Then
		_Log("Aborted while planning.")
		_EndRun()
		Return
	EndIf
	_Log("Rows to read: " & _Num($g_iRowsPlanned))

	; Backup + clear
	If $g_bClearMode Then
		If _IsOn($chkBackup) Then
			If Not _BackupTarget() Then
				If MsgBox(262144 + 48 + 4 + 256, "Backup failed", "The database backup could not be created." & @CRLF & "Continue and clear the tables anyway?", 0, $hGUI) <> 6 Then
					Return _FailStart("Import not started", "Cancelled: the backup failed and the user chose not to continue.")
				EndIf
			EndIf
		EndIf
		If Not _ClearSelectedTables($aOrdered, $sSchema) Then
			If _IsOn($chkTriggers) Then _SetTriggersForTables($aOrdered, $sSchema, True)
			Return _FailStart("Import stopped", "Clearing the target tables failed. Review the log, nothing was loaded.")
		EndIf
	EndIf
	Local $bTrig = _IsOn($chkTriggers)
	If $bTrig Then _SetTriggersForTables($aOrdered, $sSchema, False)
	$g_hRunTimer = TimerInit()

	; Load
	Local $iOk = 0, $iFail = 0
	Local $hT, $bRes, $iSkipFlag, $sSt
	Local $aDone[0]
	For $i = 0 To $iN - 1
		_PumpGui()
		If $g_bAbort Then ExitLoop
		_Status("Status: Importing " & $aOrdered[$i] & " (" & ($i + 1) & "/" & $iN & ")")
		_SetTableStatus($aOrdered[$i], "Importing...")
		$hT = TimerInit()
		$bRes = _ImportTable($aOrdered[$i], $sSchema, $aSrc[$i])
		$iSkipFlag = @extended
		If $iSkipFlag = 1 Then
			$sSt = "Skipped"
			_AddStat($aOrdered[$i], $aSrc[$i], Int(TimerDiff($hT)), $sSt)
		ElseIf $bRes Then
			$iOk += 1
			$sSt = "Done " & _Num($g_tIns)
			If $g_tDup + $g_tOrph + $g_tQuar > 0 Then $sSt &= " (+" & _Num($g_tDup + $g_tOrph + $g_tQuar) & " skipped)"
			If $g_tIns > 0 Then _Append1D($aDone, $aOrdered[$i])
			_AddStat($aOrdered[$i], $aSrc[$i], Int(TimerDiff($hT)), "OK")
		ElseIf $g_bAbort Then
			$sSt = "Aborted"
			_AddStat($aOrdered[$i], $aSrc[$i], Int(TimerDiff($hT)), "Aborted")
		Else
			$iFail += 1
			$sSt = "FAILED (" & _Num($g_tSkip) & " rows)"
			If $g_tIns > 0 Then _Append1D($aDone, $aOrdered[$i])
			_AddStat($aOrdered[$i], $aSrc[$i], Int(TimerDiff($hT)), "Failed")
		EndIf
		_SetTableStatus($aOrdered[$i], $sSt)
		_ProgressUpdate(True)
	Next

	; Post-load Ortems guards
	If $g_bOrtemsSafe And Not $g_bAbort Then
		_Status("Status: Running Ortems safety checks...")
		_FixOrtemsOrphanWOs($sSchema, $aOrdered)
		_FixOrtemsExportDateFormatDefaults($sSchema, $aDone)
	ElseIf $g_bAbort Then
		_Warn("The run was aborted. Do NOT open Ortems on a partially loaded database: run the import again.")
	EndIf
	If $bTrig Then _SetTriggersForTables($aOrdered, $sSchema, True)
	If _IsOn($chkValidate) And Not $g_bAbort Then
		_Status("Status: Validating foreign keys...")
		_ValidateForeignKeys($aOrdered, $sSchema)
	EndIf

	; Summary
	Local $sElapsed = _Fmt(TimerDiff($g_hRunTimer))
	Local $sCsv = _WriteSummaryCsv()
	_Log("=== Import finished in " & $sElapsed & " ===")
	_Log("Tables OK: " & $iOk & " | failed: " & $iFail & " | skipped: " & $g_iSkippedTables & " | inserted rows: " & _Num($g_iInsertedRows) & " | duplicates skipped: " & _Num($g_iSkippedDuplicates) & _
			" | orphan WO rows: " & _Num($g_iOrphanRowsSkipped) & " | B_STOC quarantined: " & _Num($g_iQuarantinedRows) & " | effectivity fixes: " & _Num($g_iEffFixups) & " | PL_0439 fixes: " & $g_iDateFmtFixups & _
			" | errors: " & $g_iErrorCount & " | warnings: " & $g_iWarningCount)
	If $sCsv <> "" Then _Log("Per-table summary: " & $sCsv)

	Local $sHead = "Import completed"
	Local $sBody = ""
	If $g_bAbort Then
		$sHead = "Import aborted"
		$sBody = "The import was ABORTED. Do not open Ortems on this database. Run the import again." & @CRLF & @CRLF
		_ProgressUpdate(True)
		_Status("Status: Aborted.")
	ElseIf $iFail > 0 Or $g_iErrorCount > 0 Then
		$sHead = "Import completed with issues"
		$sBody = "The load finished, but some tables or rows had problems. Review the log before opening Ortems." & @CRLF & @CRLF
		$g_iRowsDoneTotal = $g_iRowsPlanned
		_ProgressUpdate(True)
		_Status("Status: Done with issues. Errors=" & $g_iErrorCount & " Warnings=" & $g_iWarningCount)
	Else
		$sBody = "The load finished successfully." & @CRLF & @CRLF
		$g_iRowsDoneTotal = $g_iRowsPlanned
		_ProgressUpdate(True)
		_Status("Status: Done. " & _Num($g_iInsertedRows) & " rows in " & $sElapsed)
	EndIf
	$sBody &= "Time elapsed          : " & $sElapsed & @CRLF & _
			"Tables loaded OK      : " & $iOk & @CRLF & _
			"Tables failed         : " & $iFail & @CRLF & _
			"Tables skipped        : " & $g_iSkippedTables & @CRLF & _
			"Rows inserted         : " & _Num($g_iInsertedRows) & @CRLF & _
			"Duplicate rows skipped: " & _Num($g_iSkippedDuplicates) & @CRLF & _
			"Rows that failed      : " & _Num($g_iSkippedRows - $g_iOrphanRowsSkipped - $g_iQuarantinedRows) & @CRLF & _
			"Orphan WO rows skipped: " & _Num($g_iOrphanRowsSkipped) & @CRLF & _
			"B_STOC rows quarantined: " & _Num($g_iQuarantinedRows) & @CRLF & _
			"Effectivity dates set : " & _Num($g_iEffFixups) & @CRLF & _
			"Errors / warnings     : " & $g_iErrorCount & " / " & $g_iWarningCount & @CRLF & @CRLF & _
			"Log file   : " & $g_sLogFile & @CRLF & "Summary CSV: " & $sCsv
	_EndRun()
	_ShowReport($sHead, $sBody, $sHead)
EndFunc   ;==>_RunImport

; ===========================================================================
; Pre-flight (read-only)
; ===========================================================================
Func _Pad($s, $n)
	$s = String($s)
	If StringLen($s) >= $n Then Return StringLeft($s, $n - 1) & " "
	Return $s & _StrRep(" ", $n - StringLen($s))
EndFunc   ;==>_Pad

Func _StrRep($s, $n)
	Local $o = ""
	Local $i
	For $i = 1 To $n
		$o &= $s
	Next
	Return $o
EndFunc   ;==>_StrRep

Func _TargetRowCounts($sSchema)
	Local $d = ObjCreate("Scripting.Dictionary")
	Local $rs = _SqlQuery("SELECT t.name, SUM(p.row_count) FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id " & _
			"JOIN sys.dm_db_partition_stats p ON p.object_id = t.object_id AND p.index_id IN (0,1) WHERE s.name = " & _SqlQuote($sSchema) & " GROUP BY t.name")
	If @error Or Not IsObj($rs) Then Return SetError(1, 0, $d)
	While Not $rs.EOF
		$d.Add(StringUpper(String($rs.Fields(0).Value)), Int($rs.Fields(1).Value))
		$rs.MoveNext()
	WEnd
	Return $d
EndFunc   ;==>_TargetRowCounts

Func _RunPreflight()
	_SaveSettings()
	_CacheRunOptions()
	$g_bRunning = True
	_SetUiEnabled(False)
	_ResetRunState()
	_StartLog("Preflight")
	_Status("Status: Running pre-flight check...")
	_Log("=== Pre-flight check (read-only) ===")

	Local $sErr = _OpenBothConnections(True)
	If $sErr <> "" Then Return _FailStart("Pre-flight not possible", $sErr)
	Local $sSchema = StringStripWS(GUICtrlRead($inpSchema), 3)
	If $sSchema = "" Then $sSchema = "dbo"
	_LoadTargetTables($sSchema)
	Local $aTables = _GetCheckedTables()
	If UBound($aTables) = 0 Then Return _FailStart("Pre-flight not possible", "No tables are selected. Tick the tables first.")

	Local $aOrd = _PlanTables($aTables, $sSchema)
	Local $iOrph = 0
	If $g_bOrtemsSafe Then $iOrph = _BuildOrtemsSourceOrphanLists(False)
	Local $dTgtRows = _TargetRowCounts($sSchema)

	Local $sRep = _Pad("Table", 28) & _Pad("Source rows", 14) & _Pad("Target rows", 14) & "Notes" & @CRLF & _StrRep("-", 100) & @CRLF
	Local $iIssues = 0
	Local $iTotal = 0
	Local $i, $c, $sTable, $iSrc, $sNote, $aMeta, $aFb, $sTgt, $iTgtRows, $iMiss, $sMissCols, $dTc, $sNeed

	For $i = 0 To UBound($aOrd) - 1
		_PumpGui()
		If $g_bAbort Then ExitLoop
		$sTable = $aOrd[$i]
		$iSrc = _SourceRowsFor($sTable)
		If $iSrc > 0 Then $iTotal += $iSrc
		$sNote = ""
		$iTgtRows = -1
		If Not _TargetTableExists($sSchema, $sTable) Then
			$sNote = "NOT FOUND in target - will be skipped"
			$iIssues += 1
		ElseIf $g_bOrtemsSafe And _NormalizeTableName($sTable) = "B_DT" Then
			$sNote = "skipped on purpose (PL_0445)"
		Else
			$sTgt = _TgtName($sSchema, $sTable)
			If $dTgtRows.Exists(StringUpper($sTgt)) Then $iTgtRows = $dTgtRows.Item(StringUpper($sTgt))
			$aMeta = _GetTargetMeta($sSchema, $sTgt)
			If Not @error Then
				$aFb = StringSplit(StringTrimRight(StringTrimLeft(_FirebirdColumnList($sTable), 1), 1), "|", 2)
				$dTc = ObjCreate("Scripting.Dictionary")
				For $c = 0 To UBound($aMeta) - 1
					$dTc.Add(StringUpper($aMeta[$c][0]), $c)
				Next
				$iMiss = 0
				$sMissCols = ""
				For $c = 0 To UBound($aFb) - 1
					If $aFb[$c] <> "" And Not $dTc.Exists($aFb[$c]) Then
						$iMiss += 1
						If $iMiss <= 3 Then $sMissCols &= $aFb[$c] & " "
					EndIf
				Next
				If $iMiss > 0 Then
					$sNote &= $iMiss & " source column(s) not in target (" & StringStripWS($sMissCols, 2) & ") "
					$iIssues += 1
				EndIf
				$sNeed = ""
				Local $dFbSet = ObjCreate("Scripting.Dictionary")
				For $c = 0 To UBound($aFb) - 1
					If $aFb[$c] <> "" Then $dFbSet.Item($aFb[$c]) = 1
				Next
				For $c = 0 To UBound($aMeta) - 1
					If $aMeta[$c][2] Or $aMeta[$c][3] Or $aMeta[$c][5] Or $aMeta[$c][6] Or $aMeta[$c][7] = "S" Then ContinueLoop
					If Not $dFbSet.Exists(StringUpper($aMeta[$c][0])) Then $sNeed &= $aMeta[$c][0] & " "
				Next
				If $sNeed <> "" Then $sNote &= "mandatory target column(s) not in source: " & StringStripWS($sNeed, 2) & " "
			EndIf
			If $iTgtRows > 0 And Not $g_bClearMode Then $sNote &= "target already has data" & _IIf($g_bSkipDup, " (duplicates will be skipped)", " (duplicates will fail)") & " "
		EndIf
		$sRep &= _Pad($sTable, 28) & _Pad(_RowsText($iSrc), 14) & _Pad(_RowsText($iTgtRows), 14) & $sNote & @CRLF
	Next

	Local $sHead = "All checks passed"
	Local $sTop = "Selected tables: " & UBound($aTables) & "   |   After dependencies: " & UBound($aOrd) & "   |   Source rows: " & _Num($iTotal) & @CRLF
	$sTop &= "Mode: " & _IIf($g_bClearMode, "CLEAR then load", "APPEND") & "   |   Ortems safe mode: " & _IIf($g_bOrtemsSafe, "ON", "OFF") & "   |   Rows per INSERT: " & $g_iInsertRows & @CRLF
	If $iOrph > 0 Then
		$sTop &= "WARNING: " & $iOrph & " work order(s) have no phases in the source and will be skipped (PL_0170)." & @CRLF
		$iIssues += 1
	EndIf
	If $g_bClearMode Then $sTop &= "WARNING: the selected target tables (and their parents) will be emptied first." & @CRLF
	If $iIssues > 0 Then $sHead = $iIssues & " item(s) need attention"
	$sTop &= @CRLF
	_Log("Pre-flight finished. Items needing attention: " & $iIssues)
	_Status("Status: Pre-flight finished.")
	_EndRun()
	_ShowReport("Pre-flight check", $sTop & $sRep, $sHead)
EndFunc   ;==>_RunPreflight

; ===========================================================================
; Export to SQL scripts (no SQL Server needed)
; ===========================================================================
Func _SafeFileName($sName)
	Local $s = StringRegExpReplace(String($sName), '[\\/:*?"<>|]', "_")
	$s = StringStripWS($s, 3)
	If $s = "" Then $s = "table"
	Return $s
EndFunc   ;==>_SafeFileName

Func _ExportCatOf($sSqlType)
	Local $t = StringLower($sSqlType)
	If StringInStr($t, "binary") Then Return "B"
	If StringLeft($t, 4) = "date" Or StringLeft($t, 4) = "time" Then Return "D"
	If StringInStr($t, "int") Or StringInStr($t, "decimal") Or StringInStr($t, "real") Or StringInStr($t, "float") Then Return "N"
	Return "T"
EndFunc   ;==>_ExportCatOf

Func _ExportLit($v, $cat, $sSqlType)
	If _IsNull($v) Then Return "NULL"
	Local $s
	Switch $cat
		Case "B"
			If IsObj($v) Then Return "0x"
			Return _SqlBinaryLiteral($v)
		Case "D"
			If IsObj($v) Then Return "NULL"
			$s = _ToIsoDateTime($v)
			If $s = "" Then Return "NULL"
			If StringLeft($sSqlType, 4) = "date" And Not StringInStr($sSqlType, "datetime") Then Return "'" & StringLeft($s, 10) & "'"
			If StringLeft($sSqlType, 4) = "time" Then Return "'" & StringMid($s, 12, 8) & "'"
			Return "'" & $s & "'"
		Case "N"
			If IsObj($v) Then Return "NULL"
			$s = StringReplace(StringStripWS(String($v), 3), ",", ".")
			If $s = "" Then Return "NULL"
			Return $s
	EndSwitch
	Return _SqlTextLiteral(_BinaryToTextSafe($v))
EndFunc   ;==>_ExportLit

Func _FbIsExact($iSub)
	Return (Int($iSub) = 1 Or Int($iSub) = 2)
EndFunc   ;==>_FbIsExact

Func _FbDecimalType($iPrec, $iScale, $iDefPrec)
	Local $p = Int($iPrec)
	Local $s = Abs(Int($iScale))
	If $p < 1 Then $p = $iDefPrec
	If $p < $s + 1 Then $p = $s + 1
	If $p > 38 Then $p = 38
	If $s > $p Then $s = $p
	Return "decimal(" & $p & "," & $s & ")"
EndFunc   ;==>_FbDecimalType

Func _SqlTextTypeWithLength($sBase, $iLen)
	Local $n = Int($iLen)
	If $n < 1 Then $n = 1
	If $n > 8000 Then Return $sBase & "(max)"
	Return $sBase & "(" & $n & ")"
EndFunc   ;==>_SqlTextTypeWithLength

Func _MapFbTypeToSql($iType, $iSub, $iLen, $iPrec, $iScale)
	Switch $iType
		Case 7
			If _FbIsExact($iSub) Then Return _FbDecimalType($iPrec, $iScale, 5)
			Return "smallint"
		Case 8
			If _FbIsExact($iSub) Then Return _FbDecimalType($iPrec, $iScale, 10)
			Return "int"
		Case 10
			Return "real"
		Case 11, 27
			Return "float"
		Case 12
			Return "date"
		Case 13
			Return "time(0)"
		Case 14
			Return _SqlTextTypeWithLength("char", $iLen)
		Case 37
			Return _SqlTextTypeWithLength("varchar", $iLen)
		Case 35
			Return "datetime2(0)"
		Case 261
			If $iSub = 1 Then Return "nvarchar(max)"
			Return "varbinary(max)"
		Case 16
			If _FbIsExact($iSub) Then Return _FbDecimalType($iPrec, $iScale, 18)
			Return "bigint"
	EndSwitch
	Return "nvarchar(max)"
EndFunc   ;==>_MapFbTypeToSql

; Returns [n][3]: name, sql type, nullable
Func _GetFbColsForExport($sTable)
	Local $sSql = "SELECT TRIM(rf.rdb$field_name), f.rdb$field_type, COALESCE(f.rdb$field_sub_type, 0), COALESCE(f.rdb$field_length, 0), COALESCE(f.rdb$field_precision, 0), " & _
			"COALESCE(f.rdb$field_scale, 0), COALESCE(rf.rdb$null_flag, f.rdb$null_flag, 0) FROM rdb$relation_fields rf JOIN rdb$fields f ON rf.rdb$field_source = f.rdb$field_name " & _
			"WHERE rf.rdb$relation_name = '" & StringUpper(StringReplace($sTable, "'", "''")) & "' ORDER BY rf.rdb$field_position"
	Local $rs = _FbQuery($sSql, "export metadata")
	If @error Or Not IsObj($rs) Then Return SetError(1, 0, 0)
	Local $a[0][3]
	Local $r
	While Not $rs.EOF
		$r = UBound($a)
		ReDim $a[$r + 1][3]
		$a[$r][0] = String($rs.Fields(0).Value)
		$a[$r][1] = _MapFbTypeToSql(Int($rs.Fields(1).Value), Int($rs.Fields(2).Value), Int($rs.Fields(3).Value), Int($rs.Fields(4).Value), Int($rs.Fields(5).Value))
		$a[$r][2] = (Int($rs.Fields(6).Value) <> 1)
		$rs.MoveNext()
	WEnd
	If UBound($a) = 0 Then Return SetError(1, 0, 0)
	Return $a
EndFunc   ;==>_GetFbColsForExport

Func _ExportTableToScript($sTable, $sSchema, $sPath, $iTableIdx, $iTables)
	Local $aCols = _GetFbColsForExport($sTable)
	If @error Then
		_Log("ERROR: cannot read Firebird metadata for " & $sTable)
		Return SetError(1, 0, 0)
	EndIf
	Local $h = FileOpen($sPath, 2 + 8 + 128)
	If $h = -1 Then
		_Log("ERROR: cannot create " & $sPath)
		Return SetError(1, 0, 0)
	EndIf
	Local $nC = UBound($aCols)
	Local $sFull = _SqlIdent($sSchema) & "." & _SqlIdent($sTable)
	Local $c, $sColList = ""
	Local $aCat[$nC]
	For $c = 0 To $nC - 1
		If $c > 0 Then $sColList &= ","
		$sColList &= _SqlIdent($aCols[$c][0])
		$aCat[$c] = _ExportCatOf($aCols[$c][1])
	Next

	FileWriteLine($h, "-- Firebird table export: " & $sTable & "   (" & _NowStamp() & ")")
	FileWriteLine($h, "SET NOCOUNT ON;")
	FileWriteLine($h, "SET DATEFORMAT ymd;")
	FileWriteLine($h, "GO")
	FileWriteLine($h, "IF SCHEMA_ID(N" & _SqlQuote($sSchema) & ") IS NULL EXEC(N'CREATE SCHEMA " & _SqlIdent($sSchema) & "');")
	FileWriteLine($h, "GO")
	FileWriteLine($h, "IF OBJECT_ID(N" & _SqlQuote($sSchema & "." & $sTable) & ", N'U') IS NULL")
	FileWriteLine($h, "BEGIN")
	FileWriteLine($h, "    CREATE TABLE " & $sFull & " (")
	For $c = 0 To $nC - 1
		FileWriteLine($h, "        " & _SqlIdent($aCols[$c][0]) & " " & $aCols[$c][1] & _IIf($aCols[$c][2], " NULL", " NOT NULL") & _IIf($c < $nC - 1, ",", ""))
	Next
	FileWriteLine($h, "    );")
	FileWriteLine($h, "END")
	FileWriteLine($h, "GO")

	Local $rs = _FbQuery("SELECT * FROM " & $sTable, "export data " & $sTable)
	If @error Or Not IsObj($rs) Then
		FileWriteLine($h, "-- ERROR: could not read the source data.")
		FileClose($h)
		Return SetError(1, 0, 0)
	EndIf
	Local $iRows = 0
	Local $iEst = _SourceRowsFor($sTable)
	Local $aData, $nR, $r, $sTuple, $iInBatch, $sHead = "INSERT INTO " & $sFull & " (" & $sColList & ") VALUES"
	Local $iPct
	While Not $rs.EOF
		_PumpGui()
		If $g_bAbort Then
			FileWriteLine($h, "-- Export aborted before this table was finished.")
			FileClose($h)
			Return SetError(1, 0, $iRows)
		EndIf
		$aData = _FetchBlock($rs, $g_iInsertRows, $nC)
		If @error Then ExitLoop
		$nR = UBound($aData, 2)
		FileWrite($h, $sHead & @CRLF)
		For $r = 0 To $nR - 1
			$sTuple = "("
			For $c = 0 To $nC - 1
				If $c > 0 Then $sTuple &= ","
				$sTuple &= _ExportLit($aData[$c][$r], $aCat[$c], $aCols[$c][1])
			Next
			$sTuple &= ")" & _IIf($r < $nR - 1, ",", ";")
			FileWrite($h, "  " & $sTuple & @CRLF)
		Next
		FileWrite($h, "GO" & @CRLF)
		$iRows += $nR
		$g_iRowsDoneTotal += $nR
		$g_sProgText = "Exporting " & $sTable & "   " & _Num($iRows) & IIf_Total($iEst)
		_ProgressUpdate()
	WEnd
	FileWriteLine($h, "-- End of " & $sTable & ". Rows exported: " & $iRows)
	FileClose($h)
	_Log("Exported " & $sTable & " | rows " & _Num($iRows))
	Return SetError(0, 0, $iRows)
EndFunc   ;==>_ExportTableToScript

Func _RunExportSqlScripts()
	_SaveSettings()
	_CacheRunOptions()
	$g_bRunning = True
	_SetUiEnabled(False)
	_ResetRunState()
	_StartLog("Export")
	_KeepAwake(True)
	_Status("Status: Exporting SQL scripts...")
	_Log("=== SQL script export ===")

	Local $sErr = _OpenBothConnections(False)
	If $sErr <> "" Then Return _FailStart("Export not started", $sErr)
	Local $sSchema = StringStripWS(GUICtrlRead($inpSchema), 3)
	If $sSchema = "" Then $sSchema = "dbo"

	Local $aTables = _GetCheckedTables()
	If UBound($aTables) = 0 Then
		$aTables = _ListFirebirdTables()
		If @error Or UBound($aTables) = 0 Then Return _FailStart("Export not started", "No tables found in the Firebird database.")
		_Warn("No tables were ticked: exporting ALL Firebird tables.")
	EndIf
	If $g_bOrtemsSafe Then $aTables = _ApplyOrtemsSemanticOrder($aTables)

	Local $sGdb = GUICtrlRead($inpGdb)
	Local $sBase = StringRegExpReplace(_FileNameOf($sGdb), "\.[^.]*$", "")
	Local $sDir = @ScriptDir & "\Export\" & _SafeFileName($sBase) & "_" & _FileStamp()
	DirCreate($sDir)
	If Not FileExists($sDir) Then Return _FailStart("Export not started", "Could not create the export folder:" & @CRLF & $sDir)
	$g_sLastExportDir = $sDir

	Local $hM = FileOpen($sDir & "\00_RUN_ALL.sql", 2 + 8 + 128)
	If $hM = -1 Then Return _FailStart("Export not started", "Could not create the master script.")
	FileWriteLine($hM, "-- Master script. Run in SQLCMD mode (SSMS: Query > SQLCMD Mode) or run each file separately.")
	FileWriteLine($hM, "-- Source: " & $sGdb & "   Generated: " & _NowStamp())

	Local $iN = UBound($aTables)
	Local $i, $iRows, $iOk = 0, $iFail = 0, $iTotal = 0
	$g_iRowsPlanned = 0
	For $i = 0 To $iN - 1
		_PumpGui()
		If $g_bAbort Then ExitLoop
		$g_iRowsPlanned += Int(_Max0(_SourceRowsFor($aTables[$i])))
	Next
	$g_hRunTimer = TimerInit()
	Local $sFile
	For $i = 0 To $iN - 1
		_PumpGui()
		If $g_bAbort Then ExitLoop
		$sFile = StringFormat("%03d_%s.sql", $i + 1, _SafeFileName($aTables[$i]))
		_Status("Status: Exporting " & $aTables[$i] & " (" & ($i + 1) & "/" & $iN & ")")
		$iRows = _ExportTableToScript($aTables[$i], $sSchema, $sDir & "\" & $sFile, $i, $iN)
		If @error Then
			$iFail += 1
		Else
			$iOk += 1
			$iTotal += $iRows
			FileWriteLine($hM, ":r .\" & $sFile)
		EndIf
	Next
	FileClose($hM)

	Local $sHead = "Export completed"
	If $g_bAbort Then
		$sHead = "Export aborted"
	ElseIf $iFail > 0 Then
		$sHead = "Export completed with issues"
	EndIf
	_Log("Export finished. Tables " & $iOk & " | failed " & $iFail & " | rows " & _Num($iTotal))
	_Status("Status: " & $sHead & ".")
	$g_iRowsDoneTotal = $g_iRowsPlanned
	_ProgressUpdate(True)
	_EndRun()
	_ShowReport($sHead, "Tables exported : " & $iOk & @CRLF & "Tables failed   : " & $iFail & @CRLF & "Rows exported   : " & _Num($iTotal) & @CRLF & @CRLF & "Folder: " & $sDir & @CRLF & "Master script: " & $sDir & "\00_RUN_ALL.sql" & @CRLF & "Log file: " & $g_sLogFile, $sHead)
EndFunc   ;==>_RunExportSqlScripts

Func _FileNameOf($sPath)
	Local $p = StringInStr($sPath, "\", 0, -1)
	If $p = 0 Then $p = StringInStr($sPath, "/", 0, -1)
	Return StringMid($sPath, $p + 1)
EndFunc   ;==>_FileNameOf

Func _Max0($n)
	If $n < 0 Then Return 0
	Return $n
EndFunc   ;==>_Max0
