-- Recheck ownership even on error. Never act on the active document.
on ownedCopy(tmpName, tmpFile)
	tell application "Microsoft Word"
		set d to document tmpName
		if (full name of d as text) is not (tmpFile as text) then error "Wrong path" number 7211
		if not (read only of d) or not (saved of d) then error "Not an unchanged read-only copy" number 7211
		return d
	end tell
end ownedCopy

on closeCopy(tmpName, tmpFile)
	if application "Microsoft Word" is not running then return
	with timeout of 2 seconds
		set d to my ownedCopy(tmpName, tmpFile)
		tell application "Microsoft Word" to close d saving no
	end timeout
end closeCopy

on run argv
	set tmpFile to POSIX file (item 1 of argv)
	set tmpName to item 2 of argv
	set pages to ""
	if item 3 of argv is "cleanup" then
		if application "Microsoft Word" is not running then return "stopped"
		try
			with timeout of 2 seconds
				tell application "Microsoft Word"
					if not (exists document tmpName) then return "missing"
				end tell
			end timeout
			my closeCopy(tmpName, tmpFile)
			return "closed"
		on error msg number num
			if num is 7211 then return "protected"
			if num is -1743 then return "denied"
			return "retry"
		end try
	end if
	try
		tell application "Microsoft Word"
			with timeout of 40 seconds
				if exists document tmpName then return "busy"
				open tmpFile read only true add to recent files false
				set d to my ownedCopy(tmpName, tmpFile)
				repaginate d
				repeat with i from 3 to count of argv
					set r to text object of bookmark ("MDX" & item i of argv) of d
					set startPos to start of content of r
					set r to create range d start startPos end startPos
					set pg to get range information r information type active end adjusted page number
					set pages to pages & pg & linefeed
				end repeat
			end timeout
		end tell
		my closeCopy(tmpName, tmpFile)
	on error msg number num
		if num is -1743 then return "denied"
		try
			my closeCopy(tmpName, tmpFile)
		end try
		if num is -1712 then return "timeout"
		return "failed"
	end try
	return pages
end run
