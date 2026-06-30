# Firebird GDB to SQL Server Importer

A Windows desktop utility for importing data from a Firebird `.gdb` database into an existing SQL Server database schema.

The tool was designed for controlled Ortems data migration, validation, demo-data transfer, and troubleshooting scenarios where the SQL Server database structure already exists and only the data needs to be loaded or exported.

> **Important:** this application loads data into an existing SQL Server schema. It does **not** create the SQL Server database structure.

---

## Table of Contents

- [Overview](#overview)
- [Main Features](#main-features)
- [Typical Use Cases](#typical-use-cases)
- [Requirements](#requirements)
- [Repository Structure](#repository-structure)
- [How It Works](#how-it-works)
- [Quick Start](#quick-start)
- [Application Screen](#application-screen)
- [Import Options](#import-options)
- [Export SQL Scripts](#export-sql-scripts)
- [Logs and Diagnostics](#logs-and-diagnostics)
- [Settings](#settings)
- [Ortems-Specific Safety Features](#ortems-specific-safety-features)
- [Recommended Operating Practices](#recommended-operating-practices)
- [Build Instructions](#build-instructions)
- [Troubleshooting](#troubleshooting)
- [Known Limitations](#known-limitations)
- [Security and Privacy Notes](#security-and-privacy-notes)
- [License](#license)

---

## Overview

**Firebird GDB to SQL Server Importer** reads tables from a Firebird `.gdb` database using the Firebird ODBC driver and inserts the data into a SQL Server database using ADO/ODBC.

It is especially useful when working with Ortems environments where a Firebird database needs to be moved, validated, inspected, exported, or loaded into a SQL Server-based target environment.

The application provides a guided UI for:

1. Selecting a Firebird `.gdb` source file.
2. Testing the Firebird connection.
3. Configuring and testing the SQL Server target connection.
4. Loading the list of source tables.
5. Selecting the tables to import.
6. Reviewing import options.
7. Running the import with progress tracking.
8. Reviewing a final status message and detailed log file.
9. Exporting selected Firebird tables to SQL Server-compatible `.sql` scripts.

---

## Main Features

### Firebird Source Support

- Connects to a Firebird `.gdb` file through the Firebird/InterBase ODBC driver.
- Supports configurable Firebird server, port, user, and password.
- Loads Firebird user tables into a selectable table list.
- Reads Firebird metadata for columns and data types.
- Exports Firebird tables to SQL Server-compatible SQL scripts.

### SQL Server Target Support

- Connects to SQL Server through the standard SQL Server ODBC driver.
- Supports Windows Authentication.
- Supports SQL Server Authentication.
- Supports configurable target schema, usually `dbo`.
- Uses SQL Server metadata to determine destination columns, primary keys, identity columns, data types, nullability, and defaults.
- Imports into an existing schema only.

### Import Execution

- Select specific tables or load all required tables depending on the selected workflow.
- Optional clear-before-load behavior.
- Optional append mode with duplicate primary-key skipping.
- SQL Server foreign-key dependency ordering.
- Progress bar with current table and row progress.
- Abort button for long-running operations.
- Final result message showing success, warnings, errors, skipped rows, and log file location.

### Data Handling

- Preserves explicit values for SQL Server `IDENTITY` columns when source values are provided.
- Converts empty strings to `NULL` when the target column is nullable.
- Applies deterministic fallback/default values for `NOT NULL` target columns when enabled.
- Avoids invalid `DEFAULT` usage in duplicate checks and row inserts.
- Treats confirmed duplicate SQL Server rows as non-fatal when duplicate skipping is enabled.

### Export Features

- Exports selected Firebird tables to SQL Server-compatible `.sql` files.
- Creates one SQL file per table.
- Creates a master `00_RUN_ALL.sql` script.
- Includes generated table metadata comments.
- Includes SQL Server-style `CREATE TABLE` statements.
- Includes SQL Server-style `INSERT` statements.
- If no tables are selected, the export routine can export all Firebird user tables.

### Logging and Diagnostics

- Creates a separate log file for every import run.
- Creates a separate log file for every export run.
- Includes counters for inserted rows, skipped duplicate rows, skipped tables, warnings, and errors.
- Includes detailed ADO/SQL Server error capture.
- Includes optional **Verbose mode** for SQL commands, Firebird queries, return status, timing, recordset details, and row-level decisions.
- Masks sensitive connection text in verbose logging.

### User Experience

- Splash screen support using `splash.jpg`.
- Help button that opens `Help.html`.
- Persistent settings stored in `Settings.ini`.
- Clear visual button sequence:
  - `1 - Load Table List`
  - `2 - Select All`
  - `3 - Run Import`
- Live execution log inside the application window.

---

## Typical Use Cases

Use this tool when you need to:

- Move data from a Firebird `.gdb` database into SQL Server.
- Reload a SQL Server Ortems environment from a Firebird source.
- Validate Firebird-to-SQL Server migration behavior.
- Generate SQL Server-compatible scripts from Firebird data.
- Compare import results using log files.
- Build or refresh demo environments.
- Troubleshoot Ortems startup issues after migration.
- Preserve source IDs and table data during controlled reloads.

---

## Requirements

### Operating System

- Windows 10 or later is recommended.
- The tool is built with AutoIt and runs as a Windows desktop application.

### Required Drivers

Install the following drivers on the machine where the tool runs:

- **Firebird/InterBase ODBC driver**  
  The application expects the driver name:

  ```text
  Firebird/InterBase(r) driver
  ```

- **SQL Server ODBC driver**  
  The application uses:

  ```text
  Driver={SQL Server}
  ```

### Required Access

You need access to:

- The source Firebird `.gdb` file.
- Valid Firebird credentials.
- The destination SQL Server instance.
- The destination SQL Server database.
- A SQL Server login or Windows account with the required permissions.

### SQL Server Permissions

Depending on the options selected, the SQL Server account may need permission to:

- Read metadata from the target database.
- Insert rows into target tables.
- Delete or clear rows from selected target tables.
- Enable/disable table triggers.
- Enable/disable table constraints during controlled clear operations.
- Use `IDENTITY_INSERT` for tables with identity columns.

---

## Repository Structure

A typical repository layout can look like this:

```text
.
├── FirebirdGDB_to_SQLServer_Importer.au3
├── Updater_lib2.au3
├── Updater.exe
├── FileUpdate.exe
├── Help.html
├── splash.jpg
├── database.ico
├── README.md
├── log\
└── Export\
```

### File Purpose

| File | Purpose |
|---|---|
| `FirebirdGDB_to_SQLServer_Importer.au3` | Main AutoIt source code. |
| `Updater_lib2.au3` | Update helper library used by the application. |
| `Updater.exe` | External updater executable included during compilation. |
| `FileUpdate.exe` | Optional post-build/update helper executable. |
| `Help.html` | User help file opened from the `?` button. |
| `splash.jpg` | Splash screen and visual identity image. |
| `database.ico` | Application icon used by AutoIt3Wrapper. |
| `log\` | Runtime folder created automatically for logs. |
| `Export\` | Runtime folder created automatically for exported SQL scripts. |

> The `log\` and `Export\` folders are generated at runtime and normally should not be committed unless you intentionally want to publish examples.

---

## How It Works

The application follows a simple flow:

```text
Firebird .gdb file
      ↓
Firebird ODBC connection
      ↓
Table metadata and rows
      ↓
SQL Server metadata validation
      ↓
SQL Server-compatible inserts
      ↓
Existing SQL Server database schema
```

The importer uses the SQL Server target metadata to decide how to convert values. This avoids common migration issues such as inserting Firebird BLOB/text content into incompatible SQL Server column types.

For Ortems-oriented imports, the tool also applies additional ordering, validation, cleanup, and data-safety routines to reduce known startup issues after migration.

---

## Quick Start

### 1. Prepare the SQL Server Database

Before running the import, make sure the SQL Server database already contains the required schema and tables.

For Ortems scenarios, create the target database structure using the appropriate Ortems environment/database setup process before using this importer.

Do **not** run the importer against a blank SQL Server database.

### 2. Open the Application

Run the compiled executable or launch the `.au3` file from AutoIt/SciTE during development.

### 3. Select the Firebird Source

In **Source (Firebird)**:

1. Click `Browse...`.
2. Select the `.gdb` file.
3. Confirm the Firebird server.
4. Confirm the Firebird port, usually `3050`.
5. Confirm the Firebird user and password.
6. Click `Test Firebird Connection`.

Continue only when the connection succeeds.

### 4. Configure the SQL Server Target

In **Target (SQL Server)**:

1. Enter the SQL Server name or instance.
2. Enter the target database name.
3. Choose the authentication mode.
4. Enter SQL Server credentials if using SQL Server Authentication.
5. Confirm the target schema, usually `dbo`.
6. Click `Test SQL Server Connection`.

Continue only when the SQL Server connection succeeds.

### 5. Load the Table List

Click:

```text
1 - Load Table List
```

The application reads the available Firebird user tables and displays them in the **Tables to Import** list.

### 6. Select Tables

Use either:

```text
2 - Select All
```

or manually check only the tables you want to import.

### 7. Review Import Options

Before running the import, review options such as:

- Clear selected tables before load.
- Skip duplicate primary-key rows in append mode.
- Order tables by SQL Server foreign-key dependencies.
- Convert empty strings to `NULL`.
- Use safe fallback/default for `NOT NULL` target columns.
- Temporarily disable target table triggers during clear/load.
- Verbose mode.

### 8. Run the Import

Click:

```text
3 - Run Import
```

Monitor:

- Status line.
- Progress bar.
- Current table progress.
- Error and warning counters.
- Live log area.

### 9. Review Final Result

At the end, the application displays a result message.

Review the log file if the final message reports:

- Warnings.
- Errors.
- Skipped rows.
- Failed tables.
- Aborted process.
- Any Ortems sanitizer cleanup or quarantine activity.

---

## Application Screen

The application is organized into the following areas.

### Source (Firebird)

Used to select and test the source `.gdb` file.

Main fields:

- GDB file path.
- Firebird server.
- Port.
- User.
- Password.
- Firebird connection test button.
- Table-list loading button.

### Target (SQL Server)

Used to configure the target SQL Server database.

Main fields:

- SQL Server.
- Database.
- Authentication mode.
- User/password for SQL Server Authentication.
- Target schema.
- Read-only connection string preview.
- SQL Server connection test button.

### Tables to Import

Displays Firebird user tables after table loading.

Each row has:

- A checkbox to include/exclude the table.
- The table name.

### Run Area

Contains:

- `3 - Run Import` button.
- Log batch input.
- Abort button.
- Progress label.
- Progress bar.
- Current log file path.
- Verbose mode checkbox.
- Live log area.

### Bottom Buttons

| Button | Purpose |
|---|---|
| `2 - Select All` | Checks all listed tables. |
| `Clear All` | Unchecks all listed tables. |
| `Export SQL Scripts` | Exports selected Firebird tables to `.sql` files. |
| `?` | Opens `Help.html`. |
| `Clear Log` | Clears the live log area in the UI. |
| `Exit` | Saves settings and closes the application. |

---

## Import Options

### Clear Selected Tables Before Load

Clears the selected destination tables before importing data.

Use this when you want a clean reload.

Be careful: this modifies the target database and removes existing rows from the selected tables.

### Skip Duplicate PK Rows in Append Mode

When enabled, rows that already exist in the target table by primary-key logic can be skipped instead of failing the entire import.

Use this when appending data into a database that may already contain some records.

### Order Tables by SQL Server FK Dependencies

Orders selected tables using SQL Server foreign-key metadata so parent tables are loaded before dependent tables.

Recommended for most imports.

### Convert Empty Strings to NULL When Target Column Is Nullable

When the source value is blank and the target column allows `NULL`, the importer can insert `NULL` instead of an empty string.

This helps keep SQL Server data cleaner and avoids unnecessary empty-text values.

### Use Safe Fallback/Default for NULL Values in NOT NULL Columns

When a target column is mandatory and the source value is blank or null, the tool can apply deterministic fallback/default values.

This is especially useful in Ortems migration scenarios where losing an entire row can be worse than applying a controlled fallback.

Review the log after using this option.

### Temporarily Disable Target Table Triggers During Clear/Load

Temporarily disables target table triggers during the load and re-enables them afterward.

Use this when triggers would create side effects, duplicate helper rows, or slow down large imports.

The Ortems-safe runtime behavior may automatically enable this option because business triggers can interfere with a bulk reload.

### Verbose Mode

Writes detailed troubleshooting information to the log file.

Verbose logs may include:

- Firebird queries.
- SQL Server commands.
- ADO execution status.
- Recordset details.
- Execution duration.
- Row-level import decisions.

Use Verbose mode when diagnosing a problem. For routine imports, it can be left off to keep logs smaller.

---

## Export SQL Scripts

The **Export SQL Scripts** button generates SQL Server-compatible script files from the Firebird source database.

This is useful when you want to:

- Review Firebird data as SQL text.
- Share extracted data without sharing the `.gdb` file.
- Load data manually in SQL Server Management Studio.
- Keep a script-based snapshot of selected Firebird tables.

### Export Behavior

The export routine:

1. Validates the Firebird `.gdb` path.
2. Opens the Firebird connection.
3. Uses checked tables from the table list.
4. If no tables are checked, exports all Firebird user tables.
5. Creates an export folder under:

```text
.\Export\
```

6. Creates one `.sql` file per exported table.
7. Creates a master script:

```text
00_RUN_ALL.sql
```

8. Writes an export log under:

```text
.\log\
```

### Export Output Example

The generated export folder follows this pattern:

```text
.\Export\<source_database_name>_YYYYMMDD_HHMMSS\
```

Inside that folder, you will typically find:

```text
00_RUN_ALL.sql
001_TABLE_A.sql
002_TABLE_B.sql
003_TABLE_C.sql
```

The master script references the table scripts. When using SQL Server Management Studio, enable SQLCMD mode before running the master file, or execute each table script individually.

---

## Logs and Diagnostics

The application creates logs in:

```text
.\log\
```

### Import Logs

Import logs use this naming pattern:

```text
import_YYYYMMDD_HHMMSS.log
```

### Export Logs

Export logs use this naming pattern:

```text
export_YYYYMMDD_HHMMSS.log
```

### What Logs Include

Logs can include:

- Connection status.
- Selected source file.
- Target SQL Server and database.
- Selected options.
- Selected/imported/exported tables.
- Table ordering.
- Row counts.
- Inserted rows.
- Skipped duplicate rows.
- Skipped tables.
- Warnings.
- Errors.
- ADO/SQL Server native errors.
- Ortems-specific cleanup and quarantine information.
- Final summary.

### When to Keep Logs

Keep the log when:

- The import fails.
- The import completes with warnings.
- Tables are skipped.
- Duplicate rows are skipped.
- Ortems does not open after migration.
- You need to share troubleshooting evidence.

---

## Settings

User settings are stored in:

```text
.\Settings.ini
```

The settings file can store:

- Last Firebird `.gdb` path.
- Firebird server.
- Firebird port.
- Firebird user.
- Firebird password.
- SQL Server name.
- SQL Server database.
- SQL Server schema.
- Authentication mode.
- SQL Server user.
- SQL Server password.
- Import options.
- Verbose mode.
- Batch size.
- Maximum error count.

> Because `Settings.ini` can contain credentials and local paths, do not commit it to a public repository.

Recommended `.gitignore` entry:

```gitignore
Settings.ini
log/
Export/
*.log
```

---

## Ortems-Specific Safety Features

The importer includes Ortems-oriented safeguards intended to reduce common startup and data-consistency problems after migration.

These safeguards include:

- Ortems semantic table ordering before final SQL Server foreign-key ordering.
- Automatic expansion of required parent/dependency tables when possible.
- Preflight checks for work-order header/phase correspondence.
- Skipping complete orphan work-order chains from the source before loading.
- Optional quarantine of known startup-sensitive rows/tables.
- Post-import cleanup for selected Ortems startup-related issues.
- Repair of mandatory work-order version effectivity dates when safe source values can be inferred.
- Repair of selected export date-format parameters that can cause startup issues.
- Logging of all sanitizer actions so the result remains traceable.

### Important Ortems Note

If an import is aborted or completes with errors, do **not** open Ortems against the partially loaded database.

Correct the issue, review the log, and rerun the import against a known-good target state.

---

## Recommended Operating Practices

Before import:

- Confirm the SQL Server database is the intended target.
- Confirm the SQL Server schema already exists.
- Back up the target database.
- Test the Firebird connection.
- Test the SQL Server connection.
- Load the table list.
- Select the intended tables.
- Review import options carefully.

During import:

- Watch the progress bar and live log.
- Avoid interacting with the target database from another tool.
- Use Abort only when you understand the target database may be partial.

After import:

- Review the final result message.
- Review the log if warnings or errors occurred.
- Validate table counts if needed.
- Open Ortems only after confirming the import completed successfully.

For production or important test environments:

- Test in a disposable SQL Server database first.
- Keep every failed or warning log.
- Document selected options used for the final run.
- Keep a backup before any reload.

---

## Build Instructions

This project is built with AutoIt.

### Recommended Tools

- AutoIt v3.
- SciTE4AutoIt.
- AutoIt3Wrapper.

### Build Preparation

Place the required files in the project folder:

```text
.\FirebirdGDB_to_SQLServer_Importer.au3
.\Updater_lib2.au3
.\Updater.exe
.\FileUpdate.exe
.\Help.html
.\splash.jpg
.\database.ico
```

### Compile

Use AutoIt3Wrapper or SciTE to compile the main script.

The current source is configured for a 64-bit build:

```autoit
#AutoIt3Wrapper_UseX64=y
```

The compiled executable embeds selected resources such as:

- `Help.html`
- `splash.jpg`
- updater executable

### Update Local Build Paths Before Compiling

If your AutoIt3Wrapper directives reference files using machine-specific absolute paths, replace them with repository-relative paths before publishing or building from another workstation.

Use paths like:

```text
.\Updater.exe
.\Help.html
.\splash.jpg
.\FileUpdate.exe
```

Do not publish local workstation paths in public documentation or scripts.

---

## Troubleshooting

### Firebird Connection Fails

Check:

- `.gdb` file path.
- Firebird server value.
- Firebird port, usually `3050`.
- Firebird service availability.
- Firebird ODBC driver installation.
- Firebird user and password.
- File permissions.

### SQL Server Connection Fails

Check:

- SQL Server name or instance.
- Database name.
- Network/VPN access.
- Authentication mode.
- SQL Server credentials.
- SQL Server ODBC driver installation.
- User permissions.

### No Tables Are Listed

Check:

- Firebird connection succeeds.
- The `.gdb` file contains user tables.
- The selected file is the expected source database.
- The Firebird ODBC driver can read metadata.

### Import Fails Before Start

Common causes:

- Missing `.gdb` file.
- Firebird connection failed.
- SQL Server connection failed.
- No tables selected.
- Target SQL Server database or schema is missing.

### Table Import Fails

Check:

- Target table exists.
- Target columns match expected names/types.
- Required parent tables were included.
- SQL Server foreign-key ordering is enabled.
- Target constraints are valid.
- The log contains ADO/SQL Server native errors.

### Duplicate Rows Occur

Use **Skip duplicate PK rows in append mode** only when append behavior is expected.

If you intended a full reload, use **Clear selected tables before load** after confirming the target database and backup.

### Ortems Does Not Open After Import

Do not continue using the database blindly.

Review:

- Latest import log.
- Failed tables.
- Skipped rows.
- Quarantined rows.
- Ortems startup sanitizer messages.
- Work-order header/phase cleanup messages.
- Export date-format repair messages.
- Any Ortems startup error screenshot or code.

### Triggers Remain Disabled After Interruption

If the application or machine stops unexpectedly during trigger-managed loading, manually verify trigger state in SQL Server before using the database.

---

## Known Limitations

- The tool does not create the SQL Server schema.
- The target SQL Server database must already exist.
- The target tables must already exist.
- The importer is designed for Windows desktop usage.
- ODBC driver names must match the installed driver names expected by the code.
- Very large imports may generate large logs, especially with Verbose mode enabled.
- Exported SQL scripts are intended for SQL Server/T-SQL usage.
- The master export script uses SQLCMD-style `:r` references, so SQLCMD mode may be required in SQL Server Management Studio.

---

## Security and Privacy Notes

This repository should not include:

- Personal workstation paths.
- Real customer database names.
- Real server names.
- Usernames or passwords.
- Private `.gdb` databases.
- Generated `Settings.ini` files.
- Runtime logs containing environment details.
- Exported SQL scripts containing sensitive data.

Recommended `.gitignore`:

```gitignore
# Runtime configuration
Settings.ini

# Logs and exports
log/
Export/
*.log

# Local databases and backups
*.gdb
*.fbk
*.bak
*.zip
*.7z

# AutoIt build artifacts
*.exe
*.a3x
*.obj
*.res
*.pdb

# Local editor/system files
.vscode/
.idea/
.DS_Store
Thumbs.db
```

> If you intentionally publish a compiled release, attach the executable to the GitHub Release instead of committing local build artifacts to the source tree.

---

## Suggested GitHub Release Package

For an end-user release, package only what users need:

```text
FirebirdGDB_to_SQLServer_Importer.exe
Help.html
splash.jpg
README.md
```

Optionally include:

```text
Updater.exe
FileUpdate.exe
```

Do not include:

```text
Settings.ini
log\
Export\
*.gdb
*.bak
```

---

## Versioning

The current source metadata reports the application file version as:

```text
1.1.4.1
```

When publishing releases, use a GitHub tag such as:

```text
v1.1.4.1
```

Recommended release notes format:

```markdown
## v1.1.4.1

### Added
- New feature or workflow.

### Changed
- Behavior change.

### Fixed
- Bug fix.

### Notes
- Migration, build, or compatibility notes.
```

---

## License

Add your preferred license before publishing the repository publicly.

Common options:

- MIT License for permissive open-source distribution.
- Apache License 2.0 for permissive distribution with explicit patent language.
- Private/internal license if the tool is not intended for public reuse.

Until a license is added, all rights are reserved by default.

---

## Disclaimer

This tool can modify SQL Server data. Always validate the target database, selected options, and backup strategy before running imports or cleanup operations.

Use it first in a test environment before applying it to important databases.
