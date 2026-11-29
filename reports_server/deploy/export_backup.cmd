@echo off
rem Open the page that exports ALL data (database + attachments) as one encrypted file (.srbk)
rem to copy to another computer (e.g. the work server) and import there with import_backup.cmd.
rem start_reports.cmd must be running. The file is also saved in the "transfer" folder.
start "" "http://127.0.0.1:8090/__export"
