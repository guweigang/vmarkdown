# Launched with positional arguments only. No UI, and no dependency on the
# lifetime of the export window. Only an empty marker remains at handoff.
set -u
file=$1
script=$2
dir=${file%/*}
name=${file##*/}
case "$dir" in /*/mdx-*) ;; *) exit 1 ;; esac
case "$name" in *.docx) ;; *) exit 1 ;; esac
# The empty pending marker is also the per-job lock. It survives worker exit.
[ -f "$dir/pending" ] && [ ! -L "$dir/pending" ] || exit 1
[ ! -e "$file" ] && [ ! -L "$file" ] || exit 1
finish() {
    /bin/rm -f -- "$dir/pending"
    /bin/rmdir "$dir" 2>/dev/null || :
    exit 0
}

# A cancelled open event can still reach Word after the first lookup.
# Require several consecutive responsive misses before retiring the file.
missing=0
pause=1
until_time=$(( $(/bin/date +%s) + 300 ))
while [ -f "$dir/pending" ] && [ ! -e "$file" ] && [ ! -L "$file" ]; do
    result=$(/usr/bin/osascript -e "$script" "$file" "$name" cleanup) || result=retry
    case "$result" in
        closed|protected|stopped) finish ;;
        denied) exit 0 ;;
        missing)
            missing=$((missing + 1))
            [ "$missing" -lt 4 ] || finish ;;
        *) missing=0 ;;
    esac
    [ "$(/bin/date +%s)" -lt "$until_time" ] || break
    /bin/sleep "$pause"
    if [ "$pause" -lt 8 ]; then pause=$((pause * 2)); fi
done
